// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $WorkspacesTable extends Workspaces
    with TableInfo<$WorkspacesTable, Workspace> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WorkspacesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _iconMeta = const VerificationMeta('icon');
  @override
  late final GeneratedColumn<String> icon = GeneratedColumn<String>(
    'icon',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _colorHexMeta = const VerificationMeta(
    'colorHex',
  );
  @override
  late final GeneratedColumn<String> colorHex = GeneratedColumn<String>(
    'color_hex',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isPrivateMeta = const VerificationMeta(
    'isPrivate',
  );
  @override
  late final GeneratedColumn<int> isPrivate = GeneratedColumn<int>(
    'is_private',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fieldHlcsJsonMeta = const VerificationMeta(
    'fieldHlcsJson',
  );
  @override
  late final GeneratedColumn<String> fieldHlcsJson = GeneratedColumn<String>(
    'field_hlcs_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    icon,
    colorHex,
    isPrivate,
    sortOrder,
    isDeleted,
    deletedAt,
    hlcUpdatedAt,
    originDeviceId,
    fieldHlcsJson,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'workspaces';
  @override
  VerificationContext validateIntegrity(
    Insertable<Workspace> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('icon')) {
      context.handle(
        _iconMeta,
        icon.isAcceptableOrUnknown(data['icon']!, _iconMeta),
      );
    }
    if (data.containsKey('color_hex')) {
      context.handle(
        _colorHexMeta,
        colorHex.isAcceptableOrUnknown(data['color_hex']!, _colorHexMeta),
      );
    }
    if (data.containsKey('is_private')) {
      context.handle(
        _isPrivateMeta,
        isPrivate.isAcceptableOrUnknown(data['is_private']!, _isPrivateMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('field_hlcs_json')) {
      context.handle(
        _fieldHlcsJsonMeta,
        fieldHlcsJson.isAcceptableOrUnknown(
          data['field_hlcs_json']!,
          _fieldHlcsJsonMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Workspace map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Workspace(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      icon: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}icon'],
      ),
      colorHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}color_hex'],
      ),
      isPrivate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_private'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      fieldHlcsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}field_hlcs_json'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $WorkspacesTable createAlias(String alias) {
    return $WorkspacesTable(attachedDatabase, alias);
  }
}

class Workspace extends DataClass implements Insertable<Workspace> {
  final String id;
  final String name;
  final String? icon;
  final String? colorHex;
  final int isPrivate;
  final int sortOrder;
  final int isDeleted;
  final int? deletedAt;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final String fieldHlcsJson;
  final int updatedAt;
  const Workspace({
    required this.id,
    required this.name,
    this.icon,
    this.colorHex,
    required this.isPrivate,
    required this.sortOrder,
    required this.isDeleted,
    this.deletedAt,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.fieldHlcsJson,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || icon != null) {
      map['icon'] = Variable<String>(icon);
    }
    if (!nullToAbsent || colorHex != null) {
      map['color_hex'] = Variable<String>(colorHex);
    }
    map['is_private'] = Variable<int>(isPrivate);
    map['sort_order'] = Variable<int>(sortOrder);
    map['is_deleted'] = Variable<int>(isDeleted);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['field_hlcs_json'] = Variable<String>(fieldHlcsJson);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  WorkspacesCompanion toCompanion(bool nullToAbsent) {
    return WorkspacesCompanion(
      id: Value(id),
      name: Value(name),
      icon: icon == null && nullToAbsent ? const Value.absent() : Value(icon),
      colorHex: colorHex == null && nullToAbsent
          ? const Value.absent()
          : Value(colorHex),
      isPrivate: Value(isPrivate),
      sortOrder: Value(sortOrder),
      isDeleted: Value(isDeleted),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      fieldHlcsJson: Value(fieldHlcsJson),
      updatedAt: Value(updatedAt),
    );
  }

  factory Workspace.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Workspace(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      icon: serializer.fromJson<String?>(json['icon']),
      colorHex: serializer.fromJson<String?>(json['colorHex']),
      isPrivate: serializer.fromJson<int>(json['isPrivate']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      fieldHlcsJson: serializer.fromJson<String>(json['fieldHlcsJson']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'icon': serializer.toJson<String?>(icon),
      'colorHex': serializer.toJson<String?>(colorHex),
      'isPrivate': serializer.toJson<int>(isPrivate),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'fieldHlcsJson': serializer.toJson<String>(fieldHlcsJson),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Workspace copyWith({
    String? id,
    String? name,
    Value<String?> icon = const Value.absent(),
    Value<String?> colorHex = const Value.absent(),
    int? isPrivate,
    int? sortOrder,
    int? isDeleted,
    Value<int?> deletedAt = const Value.absent(),
    String? hlcUpdatedAt,
    String? originDeviceId,
    String? fieldHlcsJson,
    int? updatedAt,
  }) => Workspace(
    id: id ?? this.id,
    name: name ?? this.name,
    icon: icon.present ? icon.value : this.icon,
    colorHex: colorHex.present ? colorHex.value : this.colorHex,
    isPrivate: isPrivate ?? this.isPrivate,
    sortOrder: sortOrder ?? this.sortOrder,
    isDeleted: isDeleted ?? this.isDeleted,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    fieldHlcsJson: fieldHlcsJson ?? this.fieldHlcsJson,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Workspace copyWithCompanion(WorkspacesCompanion data) {
    return Workspace(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      icon: data.icon.present ? data.icon.value : this.icon,
      colorHex: data.colorHex.present ? data.colorHex.value : this.colorHex,
      isPrivate: data.isPrivate.present ? data.isPrivate.value : this.isPrivate,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      fieldHlcsJson: data.fieldHlcsJson.present
          ? data.fieldHlcsJson.value
          : this.fieldHlcsJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Workspace(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('icon: $icon, ')
          ..write('colorHex: $colorHex, ')
          ..write('isPrivate: $isPrivate, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('fieldHlcsJson: $fieldHlcsJson, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    icon,
    colorHex,
    isPrivate,
    sortOrder,
    isDeleted,
    deletedAt,
    hlcUpdatedAt,
    originDeviceId,
    fieldHlcsJson,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Workspace &&
          other.id == this.id &&
          other.name == this.name &&
          other.icon == this.icon &&
          other.colorHex == this.colorHex &&
          other.isPrivate == this.isPrivate &&
          other.sortOrder == this.sortOrder &&
          other.isDeleted == this.isDeleted &&
          other.deletedAt == this.deletedAt &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.fieldHlcsJson == this.fieldHlcsJson &&
          other.updatedAt == this.updatedAt);
}

class WorkspacesCompanion extends UpdateCompanion<Workspace> {
  final Value<String> id;
  final Value<String> name;
  final Value<String?> icon;
  final Value<String?> colorHex;
  final Value<int> isPrivate;
  final Value<int> sortOrder;
  final Value<int> isDeleted;
  final Value<int?> deletedAt;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<String> fieldHlcsJson;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const WorkspacesCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.icon = const Value.absent(),
    this.colorHex = const Value.absent(),
    this.isPrivate = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.fieldHlcsJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WorkspacesCompanion.insert({
    required String id,
    required String name,
    this.icon = const Value.absent(),
    this.colorHex = const Value.absent(),
    this.isPrivate = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.deletedAt = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    this.fieldHlcsJson = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       updatedAt = Value(updatedAt);
  static Insertable<Workspace> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? icon,
    Expression<String>? colorHex,
    Expression<int>? isPrivate,
    Expression<int>? sortOrder,
    Expression<int>? isDeleted,
    Expression<int>? deletedAt,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<String>? fieldHlcsJson,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (icon != null) 'icon': icon,
      if (colorHex != null) 'color_hex': colorHex,
      if (isPrivate != null) 'is_private': isPrivate,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (fieldHlcsJson != null) 'field_hlcs_json': fieldHlcsJson,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WorkspacesCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String?>? icon,
    Value<String?>? colorHex,
    Value<int>? isPrivate,
    Value<int>? sortOrder,
    Value<int>? isDeleted,
    Value<int?>? deletedAt,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<String>? fieldHlcsJson,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return WorkspacesCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      colorHex: colorHex ?? this.colorHex,
      isPrivate: isPrivate ?? this.isPrivate,
      sortOrder: sortOrder ?? this.sortOrder,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAt: deletedAt ?? this.deletedAt,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      fieldHlcsJson: fieldHlcsJson ?? this.fieldHlcsJson,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (icon.present) {
      map['icon'] = Variable<String>(icon.value);
    }
    if (colorHex.present) {
      map['color_hex'] = Variable<String>(colorHex.value);
    }
    if (isPrivate.present) {
      map['is_private'] = Variable<int>(isPrivate.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (fieldHlcsJson.present) {
      map['field_hlcs_json'] = Variable<String>(fieldHlcsJson.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WorkspacesCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('icon: $icon, ')
          ..write('colorHex: $colorHex, ')
          ..write('isPrivate: $isPrivate, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('fieldHlcsJson: $fieldHlcsJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ArchiveFoldersTable extends ArchiveFolders
    with TableInfo<$ArchiveFoldersTable, ArchiveFolder> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ArchiveFoldersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _workspaceIdMeta = const VerificationMeta(
    'workspaceId',
  );
  @override
  late final GeneratedColumn<String> workspaceId = GeneratedColumn<String>(
    'workspace_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES workspaces (id)',
    ),
  );
  static const VerificationMeta _parentIdMeta = const VerificationMeta(
    'parentId',
  );
  @override
  late final GeneratedColumn<String> parentId = GeneratedColumn<String>(
    'parent_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES archive_folders (id)',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _iconMeta = const VerificationMeta('icon');
  @override
  late final GeneratedColumn<String> icon = GeneratedColumn<String>(
    'icon',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _colorHexMeta = const VerificationMeta(
    'colorHex',
  );
  @override
  late final GeneratedColumn<String> colorHex = GeneratedColumn<String>(
    'color_hex',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isPinnedOfflineMeta = const VerificationMeta(
    'isPinnedOffline',
  );
  @override
  late final GeneratedColumn<int> isPinnedOffline = GeneratedColumn<int>(
    'is_pinned_offline',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    workspaceId,
    parentId,
    name,
    description,
    icon,
    colorHex,
    isPinnedOffline,
    sortOrder,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'archive_folders';
  @override
  VerificationContext validateIntegrity(
    Insertable<ArchiveFolder> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('workspace_id')) {
      context.handle(
        _workspaceIdMeta,
        workspaceId.isAcceptableOrUnknown(
          data['workspace_id']!,
          _workspaceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_workspaceIdMeta);
    }
    if (data.containsKey('parent_id')) {
      context.handle(
        _parentIdMeta,
        parentId.isAcceptableOrUnknown(data['parent_id']!, _parentIdMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    }
    if (data.containsKey('icon')) {
      context.handle(
        _iconMeta,
        icon.isAcceptableOrUnknown(data['icon']!, _iconMeta),
      );
    }
    if (data.containsKey('color_hex')) {
      context.handle(
        _colorHexMeta,
        colorHex.isAcceptableOrUnknown(data['color_hex']!, _colorHexMeta),
      );
    }
    if (data.containsKey('is_pinned_offline')) {
      context.handle(
        _isPinnedOfflineMeta,
        isPinnedOffline.isAcceptableOrUnknown(
          data['is_pinned_offline']!,
          _isPinnedOfflineMeta,
        ),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ArchiveFolder map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ArchiveFolder(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      workspaceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}workspace_id'],
      )!,
      parentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parent_id'],
      ),
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      ),
      icon: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}icon'],
      ),
      colorHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}color_hex'],
      ),
      isPinnedOffline: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_pinned_offline'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $ArchiveFoldersTable createAlias(String alias) {
    return $ArchiveFoldersTable(attachedDatabase, alias);
  }
}

class ArchiveFolder extends DataClass implements Insertable<ArchiveFolder> {
  final String id;
  final String workspaceId;
  final String? parentId;
  final String name;
  final String? description;
  final String? icon;
  final String? colorHex;
  final int isPinnedOffline;
  final int sortOrder;
  final int isDeleted;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final int createdAt;
  const ArchiveFolder({
    required this.id,
    required this.workspaceId,
    this.parentId,
    required this.name,
    this.description,
    this.icon,
    this.colorHex,
    required this.isPinnedOffline,
    required this.sortOrder,
    required this.isDeleted,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['workspace_id'] = Variable<String>(workspaceId);
    if (!nullToAbsent || parentId != null) {
      map['parent_id'] = Variable<String>(parentId);
    }
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || description != null) {
      map['description'] = Variable<String>(description);
    }
    if (!nullToAbsent || icon != null) {
      map['icon'] = Variable<String>(icon);
    }
    if (!nullToAbsent || colorHex != null) {
      map['color_hex'] = Variable<String>(colorHex);
    }
    map['is_pinned_offline'] = Variable<int>(isPinnedOffline);
    map['sort_order'] = Variable<int>(sortOrder);
    map['is_deleted'] = Variable<int>(isDeleted);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  ArchiveFoldersCompanion toCompanion(bool nullToAbsent) {
    return ArchiveFoldersCompanion(
      id: Value(id),
      workspaceId: Value(workspaceId),
      parentId: parentId == null && nullToAbsent
          ? const Value.absent()
          : Value(parentId),
      name: Value(name),
      description: description == null && nullToAbsent
          ? const Value.absent()
          : Value(description),
      icon: icon == null && nullToAbsent ? const Value.absent() : Value(icon),
      colorHex: colorHex == null && nullToAbsent
          ? const Value.absent()
          : Value(colorHex),
      isPinnedOffline: Value(isPinnedOffline),
      sortOrder: Value(sortOrder),
      isDeleted: Value(isDeleted),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      createdAt: Value(createdAt),
    );
  }

  factory ArchiveFolder.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ArchiveFolder(
      id: serializer.fromJson<String>(json['id']),
      workspaceId: serializer.fromJson<String>(json['workspaceId']),
      parentId: serializer.fromJson<String?>(json['parentId']),
      name: serializer.fromJson<String>(json['name']),
      description: serializer.fromJson<String?>(json['description']),
      icon: serializer.fromJson<String?>(json['icon']),
      colorHex: serializer.fromJson<String?>(json['colorHex']),
      isPinnedOffline: serializer.fromJson<int>(json['isPinnedOffline']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'workspaceId': serializer.toJson<String>(workspaceId),
      'parentId': serializer.toJson<String?>(parentId),
      'name': serializer.toJson<String>(name),
      'description': serializer.toJson<String?>(description),
      'icon': serializer.toJson<String?>(icon),
      'colorHex': serializer.toJson<String?>(colorHex),
      'isPinnedOffline': serializer.toJson<int>(isPinnedOffline),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  ArchiveFolder copyWith({
    String? id,
    String? workspaceId,
    Value<String?> parentId = const Value.absent(),
    String? name,
    Value<String?> description = const Value.absent(),
    Value<String?> icon = const Value.absent(),
    Value<String?> colorHex = const Value.absent(),
    int? isPinnedOffline,
    int? sortOrder,
    int? isDeleted,
    String? hlcUpdatedAt,
    String? originDeviceId,
    int? createdAt,
  }) => ArchiveFolder(
    id: id ?? this.id,
    workspaceId: workspaceId ?? this.workspaceId,
    parentId: parentId.present ? parentId.value : this.parentId,
    name: name ?? this.name,
    description: description.present ? description.value : this.description,
    icon: icon.present ? icon.value : this.icon,
    colorHex: colorHex.present ? colorHex.value : this.colorHex,
    isPinnedOffline: isPinnedOffline ?? this.isPinnedOffline,
    sortOrder: sortOrder ?? this.sortOrder,
    isDeleted: isDeleted ?? this.isDeleted,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    createdAt: createdAt ?? this.createdAt,
  );
  ArchiveFolder copyWithCompanion(ArchiveFoldersCompanion data) {
    return ArchiveFolder(
      id: data.id.present ? data.id.value : this.id,
      workspaceId: data.workspaceId.present
          ? data.workspaceId.value
          : this.workspaceId,
      parentId: data.parentId.present ? data.parentId.value : this.parentId,
      name: data.name.present ? data.name.value : this.name,
      description: data.description.present
          ? data.description.value
          : this.description,
      icon: data.icon.present ? data.icon.value : this.icon,
      colorHex: data.colorHex.present ? data.colorHex.value : this.colorHex,
      isPinnedOffline: data.isPinnedOffline.present
          ? data.isPinnedOffline.value
          : this.isPinnedOffline,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ArchiveFolder(')
          ..write('id: $id, ')
          ..write('workspaceId: $workspaceId, ')
          ..write('parentId: $parentId, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('icon: $icon, ')
          ..write('colorHex: $colorHex, ')
          ..write('isPinnedOffline: $isPinnedOffline, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    workspaceId,
    parentId,
    name,
    description,
    icon,
    colorHex,
    isPinnedOffline,
    sortOrder,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ArchiveFolder &&
          other.id == this.id &&
          other.workspaceId == this.workspaceId &&
          other.parentId == this.parentId &&
          other.name == this.name &&
          other.description == this.description &&
          other.icon == this.icon &&
          other.colorHex == this.colorHex &&
          other.isPinnedOffline == this.isPinnedOffline &&
          other.sortOrder == this.sortOrder &&
          other.isDeleted == this.isDeleted &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.createdAt == this.createdAt);
}

class ArchiveFoldersCompanion extends UpdateCompanion<ArchiveFolder> {
  final Value<String> id;
  final Value<String> workspaceId;
  final Value<String?> parentId;
  final Value<String> name;
  final Value<String?> description;
  final Value<String?> icon;
  final Value<String?> colorHex;
  final Value<int> isPinnedOffline;
  final Value<int> sortOrder;
  final Value<int> isDeleted;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> createdAt;
  final Value<int> rowid;
  const ArchiveFoldersCompanion({
    this.id = const Value.absent(),
    this.workspaceId = const Value.absent(),
    this.parentId = const Value.absent(),
    this.name = const Value.absent(),
    this.description = const Value.absent(),
    this.icon = const Value.absent(),
    this.colorHex = const Value.absent(),
    this.isPinnedOffline = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ArchiveFoldersCompanion.insert({
    required String id,
    required String workspaceId,
    this.parentId = const Value.absent(),
    required String name,
    this.description = const Value.absent(),
    this.icon = const Value.absent(),
    this.colorHex = const Value.absent(),
    this.isPinnedOffline = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       workspaceId = Value(workspaceId),
       name = Value(name),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       createdAt = Value(createdAt);
  static Insertable<ArchiveFolder> custom({
    Expression<String>? id,
    Expression<String>? workspaceId,
    Expression<String>? parentId,
    Expression<String>? name,
    Expression<String>? description,
    Expression<String>? icon,
    Expression<String>? colorHex,
    Expression<int>? isPinnedOffline,
    Expression<int>? sortOrder,
    Expression<int>? isDeleted,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (workspaceId != null) 'workspace_id': workspaceId,
      if (parentId != null) 'parent_id': parentId,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (icon != null) 'icon': icon,
      if (colorHex != null) 'color_hex': colorHex,
      if (isPinnedOffline != null) 'is_pinned_offline': isPinnedOffline,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ArchiveFoldersCompanion copyWith({
    Value<String>? id,
    Value<String>? workspaceId,
    Value<String?>? parentId,
    Value<String>? name,
    Value<String?>? description,
    Value<String?>? icon,
    Value<String?>? colorHex,
    Value<int>? isPinnedOffline,
    Value<int>? sortOrder,
    Value<int>? isDeleted,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return ArchiveFoldersCompanion(
      id: id ?? this.id,
      workspaceId: workspaceId ?? this.workspaceId,
      parentId: parentId ?? this.parentId,
      name: name ?? this.name,
      description: description ?? this.description,
      icon: icon ?? this.icon,
      colorHex: colorHex ?? this.colorHex,
      isPinnedOffline: isPinnedOffline ?? this.isPinnedOffline,
      sortOrder: sortOrder ?? this.sortOrder,
      isDeleted: isDeleted ?? this.isDeleted,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (workspaceId.present) {
      map['workspace_id'] = Variable<String>(workspaceId.value);
    }
    if (parentId.present) {
      map['parent_id'] = Variable<String>(parentId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (icon.present) {
      map['icon'] = Variable<String>(icon.value);
    }
    if (colorHex.present) {
      map['color_hex'] = Variable<String>(colorHex.value);
    }
    if (isPinnedOffline.present) {
      map['is_pinned_offline'] = Variable<int>(isPinnedOffline.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ArchiveFoldersCompanion(')
          ..write('id: $id, ')
          ..write('workspaceId: $workspaceId, ')
          ..write('parentId: $parentId, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('icon: $icon, ')
          ..write('colorHex: $colorHex, ')
          ..write('isPinnedOffline: $isPinnedOffline, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DocumentsTable extends Documents
    with TableInfo<$DocumentsTable, Document> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DocumentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _workspaceIdMeta = const VerificationMeta(
    'workspaceId',
  );
  @override
  late final GeneratedColumn<String> workspaceId = GeneratedColumn<String>(
    'workspace_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES workspaces (id)',
    ),
  );
  static const VerificationMeta _docTypeMeta = const VerificationMeta(
    'docType',
  );
  @override
  late final GeneratedColumn<String> docType = GeneratedColumn<String>(
    'doc_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _docNumberMeta = const VerificationMeta(
    'docNumber',
  );
  @override
  late final GeneratedColumn<String> docNumber = GeneratedColumn<String>(
    'doc_number',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _externalNumberMeta = const VerificationMeta(
    'externalNumber',
  );
  @override
  late final GeneratedColumn<String> externalNumber = GeneratedColumn<String>(
    'external_number',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _issuerMeta = const VerificationMeta('issuer');
  @override
  late final GeneratedColumn<String> issuer = GeneratedColumn<String>(
    'issuer',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _ownerNameMeta = const VerificationMeta(
    'ownerName',
  );
  @override
  late final GeneratedColumn<String> ownerName = GeneratedColumn<String>(
    'owner_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _categoryMeta = const VerificationMeta(
    'category',
  );
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
    'category',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _issueDateMeta = const VerificationMeta(
    'issueDate',
  );
  @override
  late final GeneratedColumn<int> issueDate = GeneratedColumn<int>(
    'issue_date',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dueDateMeta = const VerificationMeta(
    'dueDate',
  );
  @override
  late final GeneratedColumn<int> dueDate = GeneratedColumn<int>(
    'due_date',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _leadTimeDaysMeta = const VerificationMeta(
    'leadTimeDays',
  );
  @override
  late final GeneratedColumn<int> leadTimeDays = GeneratedColumn<int>(
    'lead_time_days',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isPerpetualMeta = const VerificationMeta(
    'isPerpetual',
  );
  @override
  late final GeneratedColumn<int> isPerpetual = GeneratedColumn<int>(
    'is_perpetual',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _deadlineModeMeta = const VerificationMeta(
    'deadlineMode',
  );
  @override
  late final GeneratedColumn<String> deadlineMode = GeneratedColumn<String>(
    'deadline_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('calendar'),
  );
  static const VerificationMeta _workdaysCountMeta = const VerificationMeta(
    'workdaysCount',
  );
  @override
  late final GeneratedColumn<int> workdaysCount = GeneratedColumn<int>(
    'workdays_count',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bufferDaysJsonMeta = const VerificationMeta(
    'bufferDaysJson',
  );
  @override
  late final GeneratedColumn<String> bufferDaysJson = GeneratedColumn<String>(
    'buffer_days_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[60,30,7,1]'),
  );
  static const VerificationMeta _statusOverrideMeta = const VerificationMeta(
    'statusOverride',
  );
  @override
  late final GeneratedColumn<String> statusOverride = GeneratedColumn<String>(
    'status_override',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _recurrenceRuleMeta = const VerificationMeta(
    'recurrenceRule',
  );
  @override
  late final GeneratedColumn<String> recurrenceRule = GeneratedColumn<String>(
    'recurrence_rule',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _parentVersionIdMeta = const VerificationMeta(
    'parentVersionId',
  );
  @override
  late final GeneratedColumn<String> parentVersionId = GeneratedColumn<String>(
    'parent_version_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _estimatedCostMeta = const VerificationMeta(
    'estimatedCost',
  );
  @override
  late final GeneratedColumn<double> estimatedCost = GeneratedColumn<double>(
    'estimated_cost',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _currencyMeta = const VerificationMeta(
    'currency',
  );
  @override
  late final GeneratedColumn<String> currency = GeneratedColumn<String>(
    'currency',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('RUB'),
  );
  static const VerificationMeta _costAmountMeta = const VerificationMeta(
    'costAmount',
  );
  @override
  late final GeneratedColumn<double> costAmount = GeneratedColumn<double>(
    'cost_amount',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _costCurrencyMeta = const VerificationMeta(
    'costCurrency',
  );
  @override
  late final GeneratedColumn<String> costCurrency = GeneratedColumn<String>(
    'cost_currency',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('RUB'),
  );
  static const VerificationMeta _physicalLocationMeta = const VerificationMeta(
    'physicalLocation',
  );
  @override
  late final GeneratedColumn<String> physicalLocation = GeneratedColumn<String>(
    'physical_location',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _custodyStatusMeta = const VerificationMeta(
    'custodyStatus',
  );
  @override
  late final GeneratedColumn<String> custodyStatus = GeneratedColumn<String>(
    'custody_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('in_storage'),
  );
  static const VerificationMeta _custodyHolderMeta = const VerificationMeta(
    'custodyHolder',
  );
  @override
  late final GeneratedColumn<String> custodyHolder = GeneratedColumn<String>(
    'custody_holder',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _custodyGivenAtMeta = const VerificationMeta(
    'custodyGivenAt',
  );
  @override
  late final GeneratedColumn<int> custodyGivenAt = GeneratedColumn<int>(
    'custody_given_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _custodyReturnDueMeta = const VerificationMeta(
    'custodyReturnDue',
  );
  @override
  late final GeneratedColumn<int> custodyReturnDue = GeneratedColumn<int>(
    'custody_return_due',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _customFieldsJsonMeta = const VerificationMeta(
    'customFieldsJson',
  );
  @override
  late final GeneratedColumn<String> customFieldsJson = GeneratedColumn<String>(
    'custom_fields_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isInboxMeta = const VerificationMeta(
    'isInbox',
  );
  @override
  late final GeneratedColumn<int> isInbox = GeneratedColumn<int>(
    'is_inbox',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _folderIdMeta = const VerificationMeta(
    'folderId',
  );
  @override
  late final GeneratedColumn<String> folderId = GeneratedColumn<String>(
    'folder_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES archive_folders (id)',
    ),
  );
  static const VerificationMeta _isArchivedMeta = const VerificationMeta(
    'isArchived',
  );
  @override
  late final GeneratedColumn<int> isArchived = GeneratedColumn<int>(
    'is_archived',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _archivedAtMeta = const VerificationMeta(
    'archivedAt',
  );
  @override
  late final GeneratedColumn<int> archivedAt = GeneratedColumn<int>(
    'archived_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _physicalStatusMeta = const VerificationMeta(
    'physicalStatus',
  );
  @override
  late final GeneratedColumn<String> physicalStatus = GeneratedColumn<String>(
    'physical_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('unknown'),
  );
  static const VerificationMeta _inventoryCodeMeta = const VerificationMeta(
    'inventoryCode',
  );
  @override
  late final GeneratedColumn<String> inventoryCode = GeneratedColumn<String>(
    'inventory_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _retentionUntilMeta = const VerificationMeta(
    'retentionUntil',
  );
  @override
  late final GeneratedColumn<int> retentionUntil = GeneratedColumn<int>(
    'retention_until',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isLockedMeta = const VerificationMeta(
    'isLocked',
  );
  @override
  late final GeneratedColumn<int> isLocked = GeneratedColumn<int>(
    'is_locked',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isPinnedOfflineMeta = const VerificationMeta(
    'isPinnedOffline',
  );
  @override
  late final GeneratedColumn<int> isPinnedOffline = GeneratedColumn<int>(
    'is_pinned_offline',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _autoRoutedRuleIdMeta = const VerificationMeta(
    'autoRoutedRuleId',
  );
  @override
  late final GeneratedColumn<String> autoRoutedRuleId = GeneratedColumn<String>(
    'auto_routed_rule_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _routingConfidenceMeta = const VerificationMeta(
    'routingConfidence',
  );
  @override
  late final GeneratedColumn<double> routingConfidence =
      GeneratedColumn<double>(
        'routing_confidence',
        aliasedName,
        true,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _routingConfirmedMeta = const VerificationMeta(
    'routingConfirmed',
  );
  @override
  late final GeneratedColumn<int> routingConfirmed = GeneratedColumn<int>(
    'routing_confirmed',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fieldHlcsJsonMeta = const VerificationMeta(
    'fieldHlcsJson',
  );
  @override
  late final GeneratedColumn<String> fieldHlcsJson = GeneratedColumn<String>(
    'field_hlcs_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    workspaceId,
    docType,
    title,
    docNumber,
    externalNumber,
    issuer,
    ownerName,
    category,
    issueDate,
    dueDate,
    leadTimeDays,
    isPerpetual,
    deadlineMode,
    workdaysCount,
    bufferDaysJson,
    statusOverride,
    recurrenceRule,
    parentVersionId,
    estimatedCost,
    currency,
    costAmount,
    costCurrency,
    physicalLocation,
    custodyStatus,
    custodyHolder,
    custodyGivenAt,
    custodyReturnDue,
    customFieldsJson,
    notes,
    isInbox,
    folderId,
    isArchived,
    archivedAt,
    physicalStatus,
    inventoryCode,
    retentionUntil,
    isLocked,
    isPinnedOffline,
    autoRoutedRuleId,
    routingConfidence,
    routingConfirmed,
    isDeleted,
    deletedAt,
    hlcUpdatedAt,
    originDeviceId,
    fieldHlcsJson,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'documents';
  @override
  VerificationContext validateIntegrity(
    Insertable<Document> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('workspace_id')) {
      context.handle(
        _workspaceIdMeta,
        workspaceId.isAcceptableOrUnknown(
          data['workspace_id']!,
          _workspaceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_workspaceIdMeta);
    }
    if (data.containsKey('doc_type')) {
      context.handle(
        _docTypeMeta,
        docType.isAcceptableOrUnknown(data['doc_type']!, _docTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_docTypeMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('doc_number')) {
      context.handle(
        _docNumberMeta,
        docNumber.isAcceptableOrUnknown(data['doc_number']!, _docNumberMeta),
      );
    }
    if (data.containsKey('external_number')) {
      context.handle(
        _externalNumberMeta,
        externalNumber.isAcceptableOrUnknown(
          data['external_number']!,
          _externalNumberMeta,
        ),
      );
    }
    if (data.containsKey('issuer')) {
      context.handle(
        _issuerMeta,
        issuer.isAcceptableOrUnknown(data['issuer']!, _issuerMeta),
      );
    }
    if (data.containsKey('owner_name')) {
      context.handle(
        _ownerNameMeta,
        ownerName.isAcceptableOrUnknown(data['owner_name']!, _ownerNameMeta),
      );
    }
    if (data.containsKey('category')) {
      context.handle(
        _categoryMeta,
        category.isAcceptableOrUnknown(data['category']!, _categoryMeta),
      );
    }
    if (data.containsKey('issue_date')) {
      context.handle(
        _issueDateMeta,
        issueDate.isAcceptableOrUnknown(data['issue_date']!, _issueDateMeta),
      );
    }
    if (data.containsKey('due_date')) {
      context.handle(
        _dueDateMeta,
        dueDate.isAcceptableOrUnknown(data['due_date']!, _dueDateMeta),
      );
    }
    if (data.containsKey('lead_time_days')) {
      context.handle(
        _leadTimeDaysMeta,
        leadTimeDays.isAcceptableOrUnknown(
          data['lead_time_days']!,
          _leadTimeDaysMeta,
        ),
      );
    }
    if (data.containsKey('is_perpetual')) {
      context.handle(
        _isPerpetualMeta,
        isPerpetual.isAcceptableOrUnknown(
          data['is_perpetual']!,
          _isPerpetualMeta,
        ),
      );
    }
    if (data.containsKey('deadline_mode')) {
      context.handle(
        _deadlineModeMeta,
        deadlineMode.isAcceptableOrUnknown(
          data['deadline_mode']!,
          _deadlineModeMeta,
        ),
      );
    }
    if (data.containsKey('workdays_count')) {
      context.handle(
        _workdaysCountMeta,
        workdaysCount.isAcceptableOrUnknown(
          data['workdays_count']!,
          _workdaysCountMeta,
        ),
      );
    }
    if (data.containsKey('buffer_days_json')) {
      context.handle(
        _bufferDaysJsonMeta,
        bufferDaysJson.isAcceptableOrUnknown(
          data['buffer_days_json']!,
          _bufferDaysJsonMeta,
        ),
      );
    }
    if (data.containsKey('status_override')) {
      context.handle(
        _statusOverrideMeta,
        statusOverride.isAcceptableOrUnknown(
          data['status_override']!,
          _statusOverrideMeta,
        ),
      );
    }
    if (data.containsKey('recurrence_rule')) {
      context.handle(
        _recurrenceRuleMeta,
        recurrenceRule.isAcceptableOrUnknown(
          data['recurrence_rule']!,
          _recurrenceRuleMeta,
        ),
      );
    }
    if (data.containsKey('parent_version_id')) {
      context.handle(
        _parentVersionIdMeta,
        parentVersionId.isAcceptableOrUnknown(
          data['parent_version_id']!,
          _parentVersionIdMeta,
        ),
      );
    }
    if (data.containsKey('estimated_cost')) {
      context.handle(
        _estimatedCostMeta,
        estimatedCost.isAcceptableOrUnknown(
          data['estimated_cost']!,
          _estimatedCostMeta,
        ),
      );
    }
    if (data.containsKey('currency')) {
      context.handle(
        _currencyMeta,
        currency.isAcceptableOrUnknown(data['currency']!, _currencyMeta),
      );
    }
    if (data.containsKey('cost_amount')) {
      context.handle(
        _costAmountMeta,
        costAmount.isAcceptableOrUnknown(data['cost_amount']!, _costAmountMeta),
      );
    }
    if (data.containsKey('cost_currency')) {
      context.handle(
        _costCurrencyMeta,
        costCurrency.isAcceptableOrUnknown(
          data['cost_currency']!,
          _costCurrencyMeta,
        ),
      );
    }
    if (data.containsKey('physical_location')) {
      context.handle(
        _physicalLocationMeta,
        physicalLocation.isAcceptableOrUnknown(
          data['physical_location']!,
          _physicalLocationMeta,
        ),
      );
    }
    if (data.containsKey('custody_status')) {
      context.handle(
        _custodyStatusMeta,
        custodyStatus.isAcceptableOrUnknown(
          data['custody_status']!,
          _custodyStatusMeta,
        ),
      );
    }
    if (data.containsKey('custody_holder')) {
      context.handle(
        _custodyHolderMeta,
        custodyHolder.isAcceptableOrUnknown(
          data['custody_holder']!,
          _custodyHolderMeta,
        ),
      );
    }
    if (data.containsKey('custody_given_at')) {
      context.handle(
        _custodyGivenAtMeta,
        custodyGivenAt.isAcceptableOrUnknown(
          data['custody_given_at']!,
          _custodyGivenAtMeta,
        ),
      );
    }
    if (data.containsKey('custody_return_due')) {
      context.handle(
        _custodyReturnDueMeta,
        custodyReturnDue.isAcceptableOrUnknown(
          data['custody_return_due']!,
          _custodyReturnDueMeta,
        ),
      );
    }
    if (data.containsKey('custom_fields_json')) {
      context.handle(
        _customFieldsJsonMeta,
        customFieldsJson.isAcceptableOrUnknown(
          data['custom_fields_json']!,
          _customFieldsJsonMeta,
        ),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('is_inbox')) {
      context.handle(
        _isInboxMeta,
        isInbox.isAcceptableOrUnknown(data['is_inbox']!, _isInboxMeta),
      );
    }
    if (data.containsKey('folder_id')) {
      context.handle(
        _folderIdMeta,
        folderId.isAcceptableOrUnknown(data['folder_id']!, _folderIdMeta),
      );
    }
    if (data.containsKey('is_archived')) {
      context.handle(
        _isArchivedMeta,
        isArchived.isAcceptableOrUnknown(data['is_archived']!, _isArchivedMeta),
      );
    }
    if (data.containsKey('archived_at')) {
      context.handle(
        _archivedAtMeta,
        archivedAt.isAcceptableOrUnknown(data['archived_at']!, _archivedAtMeta),
      );
    }
    if (data.containsKey('physical_status')) {
      context.handle(
        _physicalStatusMeta,
        physicalStatus.isAcceptableOrUnknown(
          data['physical_status']!,
          _physicalStatusMeta,
        ),
      );
    }
    if (data.containsKey('inventory_code')) {
      context.handle(
        _inventoryCodeMeta,
        inventoryCode.isAcceptableOrUnknown(
          data['inventory_code']!,
          _inventoryCodeMeta,
        ),
      );
    }
    if (data.containsKey('retention_until')) {
      context.handle(
        _retentionUntilMeta,
        retentionUntil.isAcceptableOrUnknown(
          data['retention_until']!,
          _retentionUntilMeta,
        ),
      );
    }
    if (data.containsKey('is_locked')) {
      context.handle(
        _isLockedMeta,
        isLocked.isAcceptableOrUnknown(data['is_locked']!, _isLockedMeta),
      );
    }
    if (data.containsKey('is_pinned_offline')) {
      context.handle(
        _isPinnedOfflineMeta,
        isPinnedOffline.isAcceptableOrUnknown(
          data['is_pinned_offline']!,
          _isPinnedOfflineMeta,
        ),
      );
    }
    if (data.containsKey('auto_routed_rule_id')) {
      context.handle(
        _autoRoutedRuleIdMeta,
        autoRoutedRuleId.isAcceptableOrUnknown(
          data['auto_routed_rule_id']!,
          _autoRoutedRuleIdMeta,
        ),
      );
    }
    if (data.containsKey('routing_confidence')) {
      context.handle(
        _routingConfidenceMeta,
        routingConfidence.isAcceptableOrUnknown(
          data['routing_confidence']!,
          _routingConfidenceMeta,
        ),
      );
    }
    if (data.containsKey('routing_confirmed')) {
      context.handle(
        _routingConfirmedMeta,
        routingConfirmed.isAcceptableOrUnknown(
          data['routing_confirmed']!,
          _routingConfirmedMeta,
        ),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('field_hlcs_json')) {
      context.handle(
        _fieldHlcsJsonMeta,
        fieldHlcsJson.isAcceptableOrUnknown(
          data['field_hlcs_json']!,
          _fieldHlcsJsonMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Document map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Document(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      workspaceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}workspace_id'],
      )!,
      docType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}doc_type'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      docNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}doc_number'],
      ),
      externalNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}external_number'],
      ),
      issuer: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}issuer'],
      ),
      ownerName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_name'],
      ),
      category: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category'],
      ),
      issueDate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}issue_date'],
      ),
      dueDate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}due_date'],
      ),
      leadTimeDays: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}lead_time_days'],
      )!,
      isPerpetual: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_perpetual'],
      )!,
      deadlineMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}deadline_mode'],
      )!,
      workdaysCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}workdays_count'],
      ),
      bufferDaysJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}buffer_days_json'],
      )!,
      statusOverride: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status_override'],
      ),
      recurrenceRule: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recurrence_rule'],
      ),
      parentVersionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parent_version_id'],
      ),
      estimatedCost: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}estimated_cost'],
      ),
      currency: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}currency'],
      )!,
      costAmount: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}cost_amount'],
      ),
      costCurrency: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cost_currency'],
      )!,
      physicalLocation: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}physical_location'],
      ),
      custodyStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}custody_status'],
      )!,
      custodyHolder: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}custody_holder'],
      ),
      custodyGivenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}custody_given_at'],
      ),
      custodyReturnDue: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}custody_return_due'],
      ),
      customFieldsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}custom_fields_json'],
      )!,
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      isInbox: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_inbox'],
      )!,
      folderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}folder_id'],
      ),
      isArchived: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_archived'],
      )!,
      archivedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}archived_at'],
      ),
      physicalStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}physical_status'],
      )!,
      inventoryCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}inventory_code'],
      ),
      retentionUntil: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}retention_until'],
      ),
      isLocked: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_locked'],
      )!,
      isPinnedOffline: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_pinned_offline'],
      )!,
      autoRoutedRuleId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}auto_routed_rule_id'],
      ),
      routingConfidence: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}routing_confidence'],
      ),
      routingConfirmed: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}routing_confirmed'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      fieldHlcsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}field_hlcs_json'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $DocumentsTable createAlias(String alias) {
    return $DocumentsTable(attachedDatabase, alias);
  }
}

class Document extends DataClass implements Insertable<Document> {
  final String id;
  final String workspaceId;
  final String docType;
  final String title;
  final String? docNumber;
  final String? externalNumber;
  final String? issuer;
  final String? ownerName;
  final String? category;
  final int? issueDate;
  final int? dueDate;
  final int leadTimeDays;
  final int isPerpetual;
  final String deadlineMode;
  final int? workdaysCount;
  final String bufferDaysJson;
  final String? statusOverride;
  final String? recurrenceRule;
  final String? parentVersionId;
  final double? estimatedCost;
  final String currency;

  /// Financial calendar fields (Enhancements E4.3). Kept in sync with
  /// [estimatedCost]/[currency] for existing cards.
  final double? costAmount;
  final String costCurrency;
  final String? physicalLocation;
  final String custodyStatus;
  final String? custodyHolder;
  final int? custodyGivenAt;
  final int? custodyReturnDue;
  final String customFieldsJson;
  final String? notes;
  final int isInbox;
  final String? folderId;
  final int isArchived;
  final int? archivedAt;
  final String physicalStatus;
  final String? inventoryCode;
  final int? retentionUntil;
  final int isLocked;
  final int isPinnedOffline;
  final String? autoRoutedRuleId;
  final double? routingConfidence;
  final int routingConfirmed;
  final int isDeleted;
  final int? deletedAt;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final String fieldHlcsJson;
  final int createdAt;
  final int updatedAt;
  const Document({
    required this.id,
    required this.workspaceId,
    required this.docType,
    required this.title,
    this.docNumber,
    this.externalNumber,
    this.issuer,
    this.ownerName,
    this.category,
    this.issueDate,
    this.dueDate,
    required this.leadTimeDays,
    required this.isPerpetual,
    required this.deadlineMode,
    this.workdaysCount,
    required this.bufferDaysJson,
    this.statusOverride,
    this.recurrenceRule,
    this.parentVersionId,
    this.estimatedCost,
    required this.currency,
    this.costAmount,
    required this.costCurrency,
    this.physicalLocation,
    required this.custodyStatus,
    this.custodyHolder,
    this.custodyGivenAt,
    this.custodyReturnDue,
    required this.customFieldsJson,
    this.notes,
    required this.isInbox,
    this.folderId,
    required this.isArchived,
    this.archivedAt,
    required this.physicalStatus,
    this.inventoryCode,
    this.retentionUntil,
    required this.isLocked,
    required this.isPinnedOffline,
    this.autoRoutedRuleId,
    this.routingConfidence,
    required this.routingConfirmed,
    required this.isDeleted,
    this.deletedAt,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.fieldHlcsJson,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['workspace_id'] = Variable<String>(workspaceId);
    map['doc_type'] = Variable<String>(docType);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || docNumber != null) {
      map['doc_number'] = Variable<String>(docNumber);
    }
    if (!nullToAbsent || externalNumber != null) {
      map['external_number'] = Variable<String>(externalNumber);
    }
    if (!nullToAbsent || issuer != null) {
      map['issuer'] = Variable<String>(issuer);
    }
    if (!nullToAbsent || ownerName != null) {
      map['owner_name'] = Variable<String>(ownerName);
    }
    if (!nullToAbsent || category != null) {
      map['category'] = Variable<String>(category);
    }
    if (!nullToAbsent || issueDate != null) {
      map['issue_date'] = Variable<int>(issueDate);
    }
    if (!nullToAbsent || dueDate != null) {
      map['due_date'] = Variable<int>(dueDate);
    }
    map['lead_time_days'] = Variable<int>(leadTimeDays);
    map['is_perpetual'] = Variable<int>(isPerpetual);
    map['deadline_mode'] = Variable<String>(deadlineMode);
    if (!nullToAbsent || workdaysCount != null) {
      map['workdays_count'] = Variable<int>(workdaysCount);
    }
    map['buffer_days_json'] = Variable<String>(bufferDaysJson);
    if (!nullToAbsent || statusOverride != null) {
      map['status_override'] = Variable<String>(statusOverride);
    }
    if (!nullToAbsent || recurrenceRule != null) {
      map['recurrence_rule'] = Variable<String>(recurrenceRule);
    }
    if (!nullToAbsent || parentVersionId != null) {
      map['parent_version_id'] = Variable<String>(parentVersionId);
    }
    if (!nullToAbsent || estimatedCost != null) {
      map['estimated_cost'] = Variable<double>(estimatedCost);
    }
    map['currency'] = Variable<String>(currency);
    if (!nullToAbsent || costAmount != null) {
      map['cost_amount'] = Variable<double>(costAmount);
    }
    map['cost_currency'] = Variable<String>(costCurrency);
    if (!nullToAbsent || physicalLocation != null) {
      map['physical_location'] = Variable<String>(physicalLocation);
    }
    map['custody_status'] = Variable<String>(custodyStatus);
    if (!nullToAbsent || custodyHolder != null) {
      map['custody_holder'] = Variable<String>(custodyHolder);
    }
    if (!nullToAbsent || custodyGivenAt != null) {
      map['custody_given_at'] = Variable<int>(custodyGivenAt);
    }
    if (!nullToAbsent || custodyReturnDue != null) {
      map['custody_return_due'] = Variable<int>(custodyReturnDue);
    }
    map['custom_fields_json'] = Variable<String>(customFieldsJson);
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['is_inbox'] = Variable<int>(isInbox);
    if (!nullToAbsent || folderId != null) {
      map['folder_id'] = Variable<String>(folderId);
    }
    map['is_archived'] = Variable<int>(isArchived);
    if (!nullToAbsent || archivedAt != null) {
      map['archived_at'] = Variable<int>(archivedAt);
    }
    map['physical_status'] = Variable<String>(physicalStatus);
    if (!nullToAbsent || inventoryCode != null) {
      map['inventory_code'] = Variable<String>(inventoryCode);
    }
    if (!nullToAbsent || retentionUntil != null) {
      map['retention_until'] = Variable<int>(retentionUntil);
    }
    map['is_locked'] = Variable<int>(isLocked);
    map['is_pinned_offline'] = Variable<int>(isPinnedOffline);
    if (!nullToAbsent || autoRoutedRuleId != null) {
      map['auto_routed_rule_id'] = Variable<String>(autoRoutedRuleId);
    }
    if (!nullToAbsent || routingConfidence != null) {
      map['routing_confidence'] = Variable<double>(routingConfidence);
    }
    map['routing_confirmed'] = Variable<int>(routingConfirmed);
    map['is_deleted'] = Variable<int>(isDeleted);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['field_hlcs_json'] = Variable<String>(fieldHlcsJson);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  DocumentsCompanion toCompanion(bool nullToAbsent) {
    return DocumentsCompanion(
      id: Value(id),
      workspaceId: Value(workspaceId),
      docType: Value(docType),
      title: Value(title),
      docNumber: docNumber == null && nullToAbsent
          ? const Value.absent()
          : Value(docNumber),
      externalNumber: externalNumber == null && nullToAbsent
          ? const Value.absent()
          : Value(externalNumber),
      issuer: issuer == null && nullToAbsent
          ? const Value.absent()
          : Value(issuer),
      ownerName: ownerName == null && nullToAbsent
          ? const Value.absent()
          : Value(ownerName),
      category: category == null && nullToAbsent
          ? const Value.absent()
          : Value(category),
      issueDate: issueDate == null && nullToAbsent
          ? const Value.absent()
          : Value(issueDate),
      dueDate: dueDate == null && nullToAbsent
          ? const Value.absent()
          : Value(dueDate),
      leadTimeDays: Value(leadTimeDays),
      isPerpetual: Value(isPerpetual),
      deadlineMode: Value(deadlineMode),
      workdaysCount: workdaysCount == null && nullToAbsent
          ? const Value.absent()
          : Value(workdaysCount),
      bufferDaysJson: Value(bufferDaysJson),
      statusOverride: statusOverride == null && nullToAbsent
          ? const Value.absent()
          : Value(statusOverride),
      recurrenceRule: recurrenceRule == null && nullToAbsent
          ? const Value.absent()
          : Value(recurrenceRule),
      parentVersionId: parentVersionId == null && nullToAbsent
          ? const Value.absent()
          : Value(parentVersionId),
      estimatedCost: estimatedCost == null && nullToAbsent
          ? const Value.absent()
          : Value(estimatedCost),
      currency: Value(currency),
      costAmount: costAmount == null && nullToAbsent
          ? const Value.absent()
          : Value(costAmount),
      costCurrency: Value(costCurrency),
      physicalLocation: physicalLocation == null && nullToAbsent
          ? const Value.absent()
          : Value(physicalLocation),
      custodyStatus: Value(custodyStatus),
      custodyHolder: custodyHolder == null && nullToAbsent
          ? const Value.absent()
          : Value(custodyHolder),
      custodyGivenAt: custodyGivenAt == null && nullToAbsent
          ? const Value.absent()
          : Value(custodyGivenAt),
      custodyReturnDue: custodyReturnDue == null && nullToAbsent
          ? const Value.absent()
          : Value(custodyReturnDue),
      customFieldsJson: Value(customFieldsJson),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      isInbox: Value(isInbox),
      folderId: folderId == null && nullToAbsent
          ? const Value.absent()
          : Value(folderId),
      isArchived: Value(isArchived),
      archivedAt: archivedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(archivedAt),
      physicalStatus: Value(physicalStatus),
      inventoryCode: inventoryCode == null && nullToAbsent
          ? const Value.absent()
          : Value(inventoryCode),
      retentionUntil: retentionUntil == null && nullToAbsent
          ? const Value.absent()
          : Value(retentionUntil),
      isLocked: Value(isLocked),
      isPinnedOffline: Value(isPinnedOffline),
      autoRoutedRuleId: autoRoutedRuleId == null && nullToAbsent
          ? const Value.absent()
          : Value(autoRoutedRuleId),
      routingConfidence: routingConfidence == null && nullToAbsent
          ? const Value.absent()
          : Value(routingConfidence),
      routingConfirmed: Value(routingConfirmed),
      isDeleted: Value(isDeleted),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      fieldHlcsJson: Value(fieldHlcsJson),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory Document.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Document(
      id: serializer.fromJson<String>(json['id']),
      workspaceId: serializer.fromJson<String>(json['workspaceId']),
      docType: serializer.fromJson<String>(json['docType']),
      title: serializer.fromJson<String>(json['title']),
      docNumber: serializer.fromJson<String?>(json['docNumber']),
      externalNumber: serializer.fromJson<String?>(json['externalNumber']),
      issuer: serializer.fromJson<String?>(json['issuer']),
      ownerName: serializer.fromJson<String?>(json['ownerName']),
      category: serializer.fromJson<String?>(json['category']),
      issueDate: serializer.fromJson<int?>(json['issueDate']),
      dueDate: serializer.fromJson<int?>(json['dueDate']),
      leadTimeDays: serializer.fromJson<int>(json['leadTimeDays']),
      isPerpetual: serializer.fromJson<int>(json['isPerpetual']),
      deadlineMode: serializer.fromJson<String>(json['deadlineMode']),
      workdaysCount: serializer.fromJson<int?>(json['workdaysCount']),
      bufferDaysJson: serializer.fromJson<String>(json['bufferDaysJson']),
      statusOverride: serializer.fromJson<String?>(json['statusOverride']),
      recurrenceRule: serializer.fromJson<String?>(json['recurrenceRule']),
      parentVersionId: serializer.fromJson<String?>(json['parentVersionId']),
      estimatedCost: serializer.fromJson<double?>(json['estimatedCost']),
      currency: serializer.fromJson<String>(json['currency']),
      costAmount: serializer.fromJson<double?>(json['costAmount']),
      costCurrency: serializer.fromJson<String>(json['costCurrency']),
      physicalLocation: serializer.fromJson<String?>(json['physicalLocation']),
      custodyStatus: serializer.fromJson<String>(json['custodyStatus']),
      custodyHolder: serializer.fromJson<String?>(json['custodyHolder']),
      custodyGivenAt: serializer.fromJson<int?>(json['custodyGivenAt']),
      custodyReturnDue: serializer.fromJson<int?>(json['custodyReturnDue']),
      customFieldsJson: serializer.fromJson<String>(json['customFieldsJson']),
      notes: serializer.fromJson<String?>(json['notes']),
      isInbox: serializer.fromJson<int>(json['isInbox']),
      folderId: serializer.fromJson<String?>(json['folderId']),
      isArchived: serializer.fromJson<int>(json['isArchived']),
      archivedAt: serializer.fromJson<int?>(json['archivedAt']),
      physicalStatus: serializer.fromJson<String>(json['physicalStatus']),
      inventoryCode: serializer.fromJson<String?>(json['inventoryCode']),
      retentionUntil: serializer.fromJson<int?>(json['retentionUntil']),
      isLocked: serializer.fromJson<int>(json['isLocked']),
      isPinnedOffline: serializer.fromJson<int>(json['isPinnedOffline']),
      autoRoutedRuleId: serializer.fromJson<String?>(json['autoRoutedRuleId']),
      routingConfidence: serializer.fromJson<double?>(
        json['routingConfidence'],
      ),
      routingConfirmed: serializer.fromJson<int>(json['routingConfirmed']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      fieldHlcsJson: serializer.fromJson<String>(json['fieldHlcsJson']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'workspaceId': serializer.toJson<String>(workspaceId),
      'docType': serializer.toJson<String>(docType),
      'title': serializer.toJson<String>(title),
      'docNumber': serializer.toJson<String?>(docNumber),
      'externalNumber': serializer.toJson<String?>(externalNumber),
      'issuer': serializer.toJson<String?>(issuer),
      'ownerName': serializer.toJson<String?>(ownerName),
      'category': serializer.toJson<String?>(category),
      'issueDate': serializer.toJson<int?>(issueDate),
      'dueDate': serializer.toJson<int?>(dueDate),
      'leadTimeDays': serializer.toJson<int>(leadTimeDays),
      'isPerpetual': serializer.toJson<int>(isPerpetual),
      'deadlineMode': serializer.toJson<String>(deadlineMode),
      'workdaysCount': serializer.toJson<int?>(workdaysCount),
      'bufferDaysJson': serializer.toJson<String>(bufferDaysJson),
      'statusOverride': serializer.toJson<String?>(statusOverride),
      'recurrenceRule': serializer.toJson<String?>(recurrenceRule),
      'parentVersionId': serializer.toJson<String?>(parentVersionId),
      'estimatedCost': serializer.toJson<double?>(estimatedCost),
      'currency': serializer.toJson<String>(currency),
      'costAmount': serializer.toJson<double?>(costAmount),
      'costCurrency': serializer.toJson<String>(costCurrency),
      'physicalLocation': serializer.toJson<String?>(physicalLocation),
      'custodyStatus': serializer.toJson<String>(custodyStatus),
      'custodyHolder': serializer.toJson<String?>(custodyHolder),
      'custodyGivenAt': serializer.toJson<int?>(custodyGivenAt),
      'custodyReturnDue': serializer.toJson<int?>(custodyReturnDue),
      'customFieldsJson': serializer.toJson<String>(customFieldsJson),
      'notes': serializer.toJson<String?>(notes),
      'isInbox': serializer.toJson<int>(isInbox),
      'folderId': serializer.toJson<String?>(folderId),
      'isArchived': serializer.toJson<int>(isArchived),
      'archivedAt': serializer.toJson<int?>(archivedAt),
      'physicalStatus': serializer.toJson<String>(physicalStatus),
      'inventoryCode': serializer.toJson<String?>(inventoryCode),
      'retentionUntil': serializer.toJson<int?>(retentionUntil),
      'isLocked': serializer.toJson<int>(isLocked),
      'isPinnedOffline': serializer.toJson<int>(isPinnedOffline),
      'autoRoutedRuleId': serializer.toJson<String?>(autoRoutedRuleId),
      'routingConfidence': serializer.toJson<double?>(routingConfidence),
      'routingConfirmed': serializer.toJson<int>(routingConfirmed),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'fieldHlcsJson': serializer.toJson<String>(fieldHlcsJson),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Document copyWith({
    String? id,
    String? workspaceId,
    String? docType,
    String? title,
    Value<String?> docNumber = const Value.absent(),
    Value<String?> externalNumber = const Value.absent(),
    Value<String?> issuer = const Value.absent(),
    Value<String?> ownerName = const Value.absent(),
    Value<String?> category = const Value.absent(),
    Value<int?> issueDate = const Value.absent(),
    Value<int?> dueDate = const Value.absent(),
    int? leadTimeDays,
    int? isPerpetual,
    String? deadlineMode,
    Value<int?> workdaysCount = const Value.absent(),
    String? bufferDaysJson,
    Value<String?> statusOverride = const Value.absent(),
    Value<String?> recurrenceRule = const Value.absent(),
    Value<String?> parentVersionId = const Value.absent(),
    Value<double?> estimatedCost = const Value.absent(),
    String? currency,
    Value<double?> costAmount = const Value.absent(),
    String? costCurrency,
    Value<String?> physicalLocation = const Value.absent(),
    String? custodyStatus,
    Value<String?> custodyHolder = const Value.absent(),
    Value<int?> custodyGivenAt = const Value.absent(),
    Value<int?> custodyReturnDue = const Value.absent(),
    String? customFieldsJson,
    Value<String?> notes = const Value.absent(),
    int? isInbox,
    Value<String?> folderId = const Value.absent(),
    int? isArchived,
    Value<int?> archivedAt = const Value.absent(),
    String? physicalStatus,
    Value<String?> inventoryCode = const Value.absent(),
    Value<int?> retentionUntil = const Value.absent(),
    int? isLocked,
    int? isPinnedOffline,
    Value<String?> autoRoutedRuleId = const Value.absent(),
    Value<double?> routingConfidence = const Value.absent(),
    int? routingConfirmed,
    int? isDeleted,
    Value<int?> deletedAt = const Value.absent(),
    String? hlcUpdatedAt,
    String? originDeviceId,
    String? fieldHlcsJson,
    int? createdAt,
    int? updatedAt,
  }) => Document(
    id: id ?? this.id,
    workspaceId: workspaceId ?? this.workspaceId,
    docType: docType ?? this.docType,
    title: title ?? this.title,
    docNumber: docNumber.present ? docNumber.value : this.docNumber,
    externalNumber: externalNumber.present
        ? externalNumber.value
        : this.externalNumber,
    issuer: issuer.present ? issuer.value : this.issuer,
    ownerName: ownerName.present ? ownerName.value : this.ownerName,
    category: category.present ? category.value : this.category,
    issueDate: issueDate.present ? issueDate.value : this.issueDate,
    dueDate: dueDate.present ? dueDate.value : this.dueDate,
    leadTimeDays: leadTimeDays ?? this.leadTimeDays,
    isPerpetual: isPerpetual ?? this.isPerpetual,
    deadlineMode: deadlineMode ?? this.deadlineMode,
    workdaysCount: workdaysCount.present
        ? workdaysCount.value
        : this.workdaysCount,
    bufferDaysJson: bufferDaysJson ?? this.bufferDaysJson,
    statusOverride: statusOverride.present
        ? statusOverride.value
        : this.statusOverride,
    recurrenceRule: recurrenceRule.present
        ? recurrenceRule.value
        : this.recurrenceRule,
    parentVersionId: parentVersionId.present
        ? parentVersionId.value
        : this.parentVersionId,
    estimatedCost: estimatedCost.present
        ? estimatedCost.value
        : this.estimatedCost,
    currency: currency ?? this.currency,
    costAmount: costAmount.present ? costAmount.value : this.costAmount,
    costCurrency: costCurrency ?? this.costCurrency,
    physicalLocation: physicalLocation.present
        ? physicalLocation.value
        : this.physicalLocation,
    custodyStatus: custodyStatus ?? this.custodyStatus,
    custodyHolder: custodyHolder.present
        ? custodyHolder.value
        : this.custodyHolder,
    custodyGivenAt: custodyGivenAt.present
        ? custodyGivenAt.value
        : this.custodyGivenAt,
    custodyReturnDue: custodyReturnDue.present
        ? custodyReturnDue.value
        : this.custodyReturnDue,
    customFieldsJson: customFieldsJson ?? this.customFieldsJson,
    notes: notes.present ? notes.value : this.notes,
    isInbox: isInbox ?? this.isInbox,
    folderId: folderId.present ? folderId.value : this.folderId,
    isArchived: isArchived ?? this.isArchived,
    archivedAt: archivedAt.present ? archivedAt.value : this.archivedAt,
    physicalStatus: physicalStatus ?? this.physicalStatus,
    inventoryCode: inventoryCode.present
        ? inventoryCode.value
        : this.inventoryCode,
    retentionUntil: retentionUntil.present
        ? retentionUntil.value
        : this.retentionUntil,
    isLocked: isLocked ?? this.isLocked,
    isPinnedOffline: isPinnedOffline ?? this.isPinnedOffline,
    autoRoutedRuleId: autoRoutedRuleId.present
        ? autoRoutedRuleId.value
        : this.autoRoutedRuleId,
    routingConfidence: routingConfidence.present
        ? routingConfidence.value
        : this.routingConfidence,
    routingConfirmed: routingConfirmed ?? this.routingConfirmed,
    isDeleted: isDeleted ?? this.isDeleted,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    fieldHlcsJson: fieldHlcsJson ?? this.fieldHlcsJson,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Document copyWithCompanion(DocumentsCompanion data) {
    return Document(
      id: data.id.present ? data.id.value : this.id,
      workspaceId: data.workspaceId.present
          ? data.workspaceId.value
          : this.workspaceId,
      docType: data.docType.present ? data.docType.value : this.docType,
      title: data.title.present ? data.title.value : this.title,
      docNumber: data.docNumber.present ? data.docNumber.value : this.docNumber,
      externalNumber: data.externalNumber.present
          ? data.externalNumber.value
          : this.externalNumber,
      issuer: data.issuer.present ? data.issuer.value : this.issuer,
      ownerName: data.ownerName.present ? data.ownerName.value : this.ownerName,
      category: data.category.present ? data.category.value : this.category,
      issueDate: data.issueDate.present ? data.issueDate.value : this.issueDate,
      dueDate: data.dueDate.present ? data.dueDate.value : this.dueDate,
      leadTimeDays: data.leadTimeDays.present
          ? data.leadTimeDays.value
          : this.leadTimeDays,
      isPerpetual: data.isPerpetual.present
          ? data.isPerpetual.value
          : this.isPerpetual,
      deadlineMode: data.deadlineMode.present
          ? data.deadlineMode.value
          : this.deadlineMode,
      workdaysCount: data.workdaysCount.present
          ? data.workdaysCount.value
          : this.workdaysCount,
      bufferDaysJson: data.bufferDaysJson.present
          ? data.bufferDaysJson.value
          : this.bufferDaysJson,
      statusOverride: data.statusOverride.present
          ? data.statusOverride.value
          : this.statusOverride,
      recurrenceRule: data.recurrenceRule.present
          ? data.recurrenceRule.value
          : this.recurrenceRule,
      parentVersionId: data.parentVersionId.present
          ? data.parentVersionId.value
          : this.parentVersionId,
      estimatedCost: data.estimatedCost.present
          ? data.estimatedCost.value
          : this.estimatedCost,
      currency: data.currency.present ? data.currency.value : this.currency,
      costAmount: data.costAmount.present
          ? data.costAmount.value
          : this.costAmount,
      costCurrency: data.costCurrency.present
          ? data.costCurrency.value
          : this.costCurrency,
      physicalLocation: data.physicalLocation.present
          ? data.physicalLocation.value
          : this.physicalLocation,
      custodyStatus: data.custodyStatus.present
          ? data.custodyStatus.value
          : this.custodyStatus,
      custodyHolder: data.custodyHolder.present
          ? data.custodyHolder.value
          : this.custodyHolder,
      custodyGivenAt: data.custodyGivenAt.present
          ? data.custodyGivenAt.value
          : this.custodyGivenAt,
      custodyReturnDue: data.custodyReturnDue.present
          ? data.custodyReturnDue.value
          : this.custodyReturnDue,
      customFieldsJson: data.customFieldsJson.present
          ? data.customFieldsJson.value
          : this.customFieldsJson,
      notes: data.notes.present ? data.notes.value : this.notes,
      isInbox: data.isInbox.present ? data.isInbox.value : this.isInbox,
      folderId: data.folderId.present ? data.folderId.value : this.folderId,
      isArchived: data.isArchived.present
          ? data.isArchived.value
          : this.isArchived,
      archivedAt: data.archivedAt.present
          ? data.archivedAt.value
          : this.archivedAt,
      physicalStatus: data.physicalStatus.present
          ? data.physicalStatus.value
          : this.physicalStatus,
      inventoryCode: data.inventoryCode.present
          ? data.inventoryCode.value
          : this.inventoryCode,
      retentionUntil: data.retentionUntil.present
          ? data.retentionUntil.value
          : this.retentionUntil,
      isLocked: data.isLocked.present ? data.isLocked.value : this.isLocked,
      isPinnedOffline: data.isPinnedOffline.present
          ? data.isPinnedOffline.value
          : this.isPinnedOffline,
      autoRoutedRuleId: data.autoRoutedRuleId.present
          ? data.autoRoutedRuleId.value
          : this.autoRoutedRuleId,
      routingConfidence: data.routingConfidence.present
          ? data.routingConfidence.value
          : this.routingConfidence,
      routingConfirmed: data.routingConfirmed.present
          ? data.routingConfirmed.value
          : this.routingConfirmed,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      fieldHlcsJson: data.fieldHlcsJson.present
          ? data.fieldHlcsJson.value
          : this.fieldHlcsJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Document(')
          ..write('id: $id, ')
          ..write('workspaceId: $workspaceId, ')
          ..write('docType: $docType, ')
          ..write('title: $title, ')
          ..write('docNumber: $docNumber, ')
          ..write('externalNumber: $externalNumber, ')
          ..write('issuer: $issuer, ')
          ..write('ownerName: $ownerName, ')
          ..write('category: $category, ')
          ..write('issueDate: $issueDate, ')
          ..write('dueDate: $dueDate, ')
          ..write('leadTimeDays: $leadTimeDays, ')
          ..write('isPerpetual: $isPerpetual, ')
          ..write('deadlineMode: $deadlineMode, ')
          ..write('workdaysCount: $workdaysCount, ')
          ..write('bufferDaysJson: $bufferDaysJson, ')
          ..write('statusOverride: $statusOverride, ')
          ..write('recurrenceRule: $recurrenceRule, ')
          ..write('parentVersionId: $parentVersionId, ')
          ..write('estimatedCost: $estimatedCost, ')
          ..write('currency: $currency, ')
          ..write('costAmount: $costAmount, ')
          ..write('costCurrency: $costCurrency, ')
          ..write('physicalLocation: $physicalLocation, ')
          ..write('custodyStatus: $custodyStatus, ')
          ..write('custodyHolder: $custodyHolder, ')
          ..write('custodyGivenAt: $custodyGivenAt, ')
          ..write('custodyReturnDue: $custodyReturnDue, ')
          ..write('customFieldsJson: $customFieldsJson, ')
          ..write('notes: $notes, ')
          ..write('isInbox: $isInbox, ')
          ..write('folderId: $folderId, ')
          ..write('isArchived: $isArchived, ')
          ..write('archivedAt: $archivedAt, ')
          ..write('physicalStatus: $physicalStatus, ')
          ..write('inventoryCode: $inventoryCode, ')
          ..write('retentionUntil: $retentionUntil, ')
          ..write('isLocked: $isLocked, ')
          ..write('isPinnedOffline: $isPinnedOffline, ')
          ..write('autoRoutedRuleId: $autoRoutedRuleId, ')
          ..write('routingConfidence: $routingConfidence, ')
          ..write('routingConfirmed: $routingConfirmed, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('fieldHlcsJson: $fieldHlcsJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    workspaceId,
    docType,
    title,
    docNumber,
    externalNumber,
    issuer,
    ownerName,
    category,
    issueDate,
    dueDate,
    leadTimeDays,
    isPerpetual,
    deadlineMode,
    workdaysCount,
    bufferDaysJson,
    statusOverride,
    recurrenceRule,
    parentVersionId,
    estimatedCost,
    currency,
    costAmount,
    costCurrency,
    physicalLocation,
    custodyStatus,
    custodyHolder,
    custodyGivenAt,
    custodyReturnDue,
    customFieldsJson,
    notes,
    isInbox,
    folderId,
    isArchived,
    archivedAt,
    physicalStatus,
    inventoryCode,
    retentionUntil,
    isLocked,
    isPinnedOffline,
    autoRoutedRuleId,
    routingConfidence,
    routingConfirmed,
    isDeleted,
    deletedAt,
    hlcUpdatedAt,
    originDeviceId,
    fieldHlcsJson,
    createdAt,
    updatedAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Document &&
          other.id == this.id &&
          other.workspaceId == this.workspaceId &&
          other.docType == this.docType &&
          other.title == this.title &&
          other.docNumber == this.docNumber &&
          other.externalNumber == this.externalNumber &&
          other.issuer == this.issuer &&
          other.ownerName == this.ownerName &&
          other.category == this.category &&
          other.issueDate == this.issueDate &&
          other.dueDate == this.dueDate &&
          other.leadTimeDays == this.leadTimeDays &&
          other.isPerpetual == this.isPerpetual &&
          other.deadlineMode == this.deadlineMode &&
          other.workdaysCount == this.workdaysCount &&
          other.bufferDaysJson == this.bufferDaysJson &&
          other.statusOverride == this.statusOverride &&
          other.recurrenceRule == this.recurrenceRule &&
          other.parentVersionId == this.parentVersionId &&
          other.estimatedCost == this.estimatedCost &&
          other.currency == this.currency &&
          other.costAmount == this.costAmount &&
          other.costCurrency == this.costCurrency &&
          other.physicalLocation == this.physicalLocation &&
          other.custodyStatus == this.custodyStatus &&
          other.custodyHolder == this.custodyHolder &&
          other.custodyGivenAt == this.custodyGivenAt &&
          other.custodyReturnDue == this.custodyReturnDue &&
          other.customFieldsJson == this.customFieldsJson &&
          other.notes == this.notes &&
          other.isInbox == this.isInbox &&
          other.folderId == this.folderId &&
          other.isArchived == this.isArchived &&
          other.archivedAt == this.archivedAt &&
          other.physicalStatus == this.physicalStatus &&
          other.inventoryCode == this.inventoryCode &&
          other.retentionUntil == this.retentionUntil &&
          other.isLocked == this.isLocked &&
          other.isPinnedOffline == this.isPinnedOffline &&
          other.autoRoutedRuleId == this.autoRoutedRuleId &&
          other.routingConfidence == this.routingConfidence &&
          other.routingConfirmed == this.routingConfirmed &&
          other.isDeleted == this.isDeleted &&
          other.deletedAt == this.deletedAt &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.fieldHlcsJson == this.fieldHlcsJson &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class DocumentsCompanion extends UpdateCompanion<Document> {
  final Value<String> id;
  final Value<String> workspaceId;
  final Value<String> docType;
  final Value<String> title;
  final Value<String?> docNumber;
  final Value<String?> externalNumber;
  final Value<String?> issuer;
  final Value<String?> ownerName;
  final Value<String?> category;
  final Value<int?> issueDate;
  final Value<int?> dueDate;
  final Value<int> leadTimeDays;
  final Value<int> isPerpetual;
  final Value<String> deadlineMode;
  final Value<int?> workdaysCount;
  final Value<String> bufferDaysJson;
  final Value<String?> statusOverride;
  final Value<String?> recurrenceRule;
  final Value<String?> parentVersionId;
  final Value<double?> estimatedCost;
  final Value<String> currency;
  final Value<double?> costAmount;
  final Value<String> costCurrency;
  final Value<String?> physicalLocation;
  final Value<String> custodyStatus;
  final Value<String?> custodyHolder;
  final Value<int?> custodyGivenAt;
  final Value<int?> custodyReturnDue;
  final Value<String> customFieldsJson;
  final Value<String?> notes;
  final Value<int> isInbox;
  final Value<String?> folderId;
  final Value<int> isArchived;
  final Value<int?> archivedAt;
  final Value<String> physicalStatus;
  final Value<String?> inventoryCode;
  final Value<int?> retentionUntil;
  final Value<int> isLocked;
  final Value<int> isPinnedOffline;
  final Value<String?> autoRoutedRuleId;
  final Value<double?> routingConfidence;
  final Value<int> routingConfirmed;
  final Value<int> isDeleted;
  final Value<int?> deletedAt;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<String> fieldHlcsJson;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const DocumentsCompanion({
    this.id = const Value.absent(),
    this.workspaceId = const Value.absent(),
    this.docType = const Value.absent(),
    this.title = const Value.absent(),
    this.docNumber = const Value.absent(),
    this.externalNumber = const Value.absent(),
    this.issuer = const Value.absent(),
    this.ownerName = const Value.absent(),
    this.category = const Value.absent(),
    this.issueDate = const Value.absent(),
    this.dueDate = const Value.absent(),
    this.leadTimeDays = const Value.absent(),
    this.isPerpetual = const Value.absent(),
    this.deadlineMode = const Value.absent(),
    this.workdaysCount = const Value.absent(),
    this.bufferDaysJson = const Value.absent(),
    this.statusOverride = const Value.absent(),
    this.recurrenceRule = const Value.absent(),
    this.parentVersionId = const Value.absent(),
    this.estimatedCost = const Value.absent(),
    this.currency = const Value.absent(),
    this.costAmount = const Value.absent(),
    this.costCurrency = const Value.absent(),
    this.physicalLocation = const Value.absent(),
    this.custodyStatus = const Value.absent(),
    this.custodyHolder = const Value.absent(),
    this.custodyGivenAt = const Value.absent(),
    this.custodyReturnDue = const Value.absent(),
    this.customFieldsJson = const Value.absent(),
    this.notes = const Value.absent(),
    this.isInbox = const Value.absent(),
    this.folderId = const Value.absent(),
    this.isArchived = const Value.absent(),
    this.archivedAt = const Value.absent(),
    this.physicalStatus = const Value.absent(),
    this.inventoryCode = const Value.absent(),
    this.retentionUntil = const Value.absent(),
    this.isLocked = const Value.absent(),
    this.isPinnedOffline = const Value.absent(),
    this.autoRoutedRuleId = const Value.absent(),
    this.routingConfidence = const Value.absent(),
    this.routingConfirmed = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.fieldHlcsJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DocumentsCompanion.insert({
    required String id,
    required String workspaceId,
    required String docType,
    required String title,
    this.docNumber = const Value.absent(),
    this.externalNumber = const Value.absent(),
    this.issuer = const Value.absent(),
    this.ownerName = const Value.absent(),
    this.category = const Value.absent(),
    this.issueDate = const Value.absent(),
    this.dueDate = const Value.absent(),
    this.leadTimeDays = const Value.absent(),
    this.isPerpetual = const Value.absent(),
    this.deadlineMode = const Value.absent(),
    this.workdaysCount = const Value.absent(),
    this.bufferDaysJson = const Value.absent(),
    this.statusOverride = const Value.absent(),
    this.recurrenceRule = const Value.absent(),
    this.parentVersionId = const Value.absent(),
    this.estimatedCost = const Value.absent(),
    this.currency = const Value.absent(),
    this.costAmount = const Value.absent(),
    this.costCurrency = const Value.absent(),
    this.physicalLocation = const Value.absent(),
    this.custodyStatus = const Value.absent(),
    this.custodyHolder = const Value.absent(),
    this.custodyGivenAt = const Value.absent(),
    this.custodyReturnDue = const Value.absent(),
    this.customFieldsJson = const Value.absent(),
    this.notes = const Value.absent(),
    this.isInbox = const Value.absent(),
    this.folderId = const Value.absent(),
    this.isArchived = const Value.absent(),
    this.archivedAt = const Value.absent(),
    this.physicalStatus = const Value.absent(),
    this.inventoryCode = const Value.absent(),
    this.retentionUntil = const Value.absent(),
    this.isLocked = const Value.absent(),
    this.isPinnedOffline = const Value.absent(),
    this.autoRoutedRuleId = const Value.absent(),
    this.routingConfidence = const Value.absent(),
    this.routingConfirmed = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.deletedAt = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    this.fieldHlcsJson = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       workspaceId = Value(workspaceId),
       docType = Value(docType),
       title = Value(title),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<Document> custom({
    Expression<String>? id,
    Expression<String>? workspaceId,
    Expression<String>? docType,
    Expression<String>? title,
    Expression<String>? docNumber,
    Expression<String>? externalNumber,
    Expression<String>? issuer,
    Expression<String>? ownerName,
    Expression<String>? category,
    Expression<int>? issueDate,
    Expression<int>? dueDate,
    Expression<int>? leadTimeDays,
    Expression<int>? isPerpetual,
    Expression<String>? deadlineMode,
    Expression<int>? workdaysCount,
    Expression<String>? bufferDaysJson,
    Expression<String>? statusOverride,
    Expression<String>? recurrenceRule,
    Expression<String>? parentVersionId,
    Expression<double>? estimatedCost,
    Expression<String>? currency,
    Expression<double>? costAmount,
    Expression<String>? costCurrency,
    Expression<String>? physicalLocation,
    Expression<String>? custodyStatus,
    Expression<String>? custodyHolder,
    Expression<int>? custodyGivenAt,
    Expression<int>? custodyReturnDue,
    Expression<String>? customFieldsJson,
    Expression<String>? notes,
    Expression<int>? isInbox,
    Expression<String>? folderId,
    Expression<int>? isArchived,
    Expression<int>? archivedAt,
    Expression<String>? physicalStatus,
    Expression<String>? inventoryCode,
    Expression<int>? retentionUntil,
    Expression<int>? isLocked,
    Expression<int>? isPinnedOffline,
    Expression<String>? autoRoutedRuleId,
    Expression<double>? routingConfidence,
    Expression<int>? routingConfirmed,
    Expression<int>? isDeleted,
    Expression<int>? deletedAt,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<String>? fieldHlcsJson,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (workspaceId != null) 'workspace_id': workspaceId,
      if (docType != null) 'doc_type': docType,
      if (title != null) 'title': title,
      if (docNumber != null) 'doc_number': docNumber,
      if (externalNumber != null) 'external_number': externalNumber,
      if (issuer != null) 'issuer': issuer,
      if (ownerName != null) 'owner_name': ownerName,
      if (category != null) 'category': category,
      if (issueDate != null) 'issue_date': issueDate,
      if (dueDate != null) 'due_date': dueDate,
      if (leadTimeDays != null) 'lead_time_days': leadTimeDays,
      if (isPerpetual != null) 'is_perpetual': isPerpetual,
      if (deadlineMode != null) 'deadline_mode': deadlineMode,
      if (workdaysCount != null) 'workdays_count': workdaysCount,
      if (bufferDaysJson != null) 'buffer_days_json': bufferDaysJson,
      if (statusOverride != null) 'status_override': statusOverride,
      if (recurrenceRule != null) 'recurrence_rule': recurrenceRule,
      if (parentVersionId != null) 'parent_version_id': parentVersionId,
      if (estimatedCost != null) 'estimated_cost': estimatedCost,
      if (currency != null) 'currency': currency,
      if (costAmount != null) 'cost_amount': costAmount,
      if (costCurrency != null) 'cost_currency': costCurrency,
      if (physicalLocation != null) 'physical_location': physicalLocation,
      if (custodyStatus != null) 'custody_status': custodyStatus,
      if (custodyHolder != null) 'custody_holder': custodyHolder,
      if (custodyGivenAt != null) 'custody_given_at': custodyGivenAt,
      if (custodyReturnDue != null) 'custody_return_due': custodyReturnDue,
      if (customFieldsJson != null) 'custom_fields_json': customFieldsJson,
      if (notes != null) 'notes': notes,
      if (isInbox != null) 'is_inbox': isInbox,
      if (folderId != null) 'folder_id': folderId,
      if (isArchived != null) 'is_archived': isArchived,
      if (archivedAt != null) 'archived_at': archivedAt,
      if (physicalStatus != null) 'physical_status': physicalStatus,
      if (inventoryCode != null) 'inventory_code': inventoryCode,
      if (retentionUntil != null) 'retention_until': retentionUntil,
      if (isLocked != null) 'is_locked': isLocked,
      if (isPinnedOffline != null) 'is_pinned_offline': isPinnedOffline,
      if (autoRoutedRuleId != null) 'auto_routed_rule_id': autoRoutedRuleId,
      if (routingConfidence != null) 'routing_confidence': routingConfidence,
      if (routingConfirmed != null) 'routing_confirmed': routingConfirmed,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (fieldHlcsJson != null) 'field_hlcs_json': fieldHlcsJson,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DocumentsCompanion copyWith({
    Value<String>? id,
    Value<String>? workspaceId,
    Value<String>? docType,
    Value<String>? title,
    Value<String?>? docNumber,
    Value<String?>? externalNumber,
    Value<String?>? issuer,
    Value<String?>? ownerName,
    Value<String?>? category,
    Value<int?>? issueDate,
    Value<int?>? dueDate,
    Value<int>? leadTimeDays,
    Value<int>? isPerpetual,
    Value<String>? deadlineMode,
    Value<int?>? workdaysCount,
    Value<String>? bufferDaysJson,
    Value<String?>? statusOverride,
    Value<String?>? recurrenceRule,
    Value<String?>? parentVersionId,
    Value<double?>? estimatedCost,
    Value<String>? currency,
    Value<double?>? costAmount,
    Value<String>? costCurrency,
    Value<String?>? physicalLocation,
    Value<String>? custodyStatus,
    Value<String?>? custodyHolder,
    Value<int?>? custodyGivenAt,
    Value<int?>? custodyReturnDue,
    Value<String>? customFieldsJson,
    Value<String?>? notes,
    Value<int>? isInbox,
    Value<String?>? folderId,
    Value<int>? isArchived,
    Value<int?>? archivedAt,
    Value<String>? physicalStatus,
    Value<String?>? inventoryCode,
    Value<int?>? retentionUntil,
    Value<int>? isLocked,
    Value<int>? isPinnedOffline,
    Value<String?>? autoRoutedRuleId,
    Value<double?>? routingConfidence,
    Value<int>? routingConfirmed,
    Value<int>? isDeleted,
    Value<int?>? deletedAt,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<String>? fieldHlcsJson,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return DocumentsCompanion(
      id: id ?? this.id,
      workspaceId: workspaceId ?? this.workspaceId,
      docType: docType ?? this.docType,
      title: title ?? this.title,
      docNumber: docNumber ?? this.docNumber,
      externalNumber: externalNumber ?? this.externalNumber,
      issuer: issuer ?? this.issuer,
      ownerName: ownerName ?? this.ownerName,
      category: category ?? this.category,
      issueDate: issueDate ?? this.issueDate,
      dueDate: dueDate ?? this.dueDate,
      leadTimeDays: leadTimeDays ?? this.leadTimeDays,
      isPerpetual: isPerpetual ?? this.isPerpetual,
      deadlineMode: deadlineMode ?? this.deadlineMode,
      workdaysCount: workdaysCount ?? this.workdaysCount,
      bufferDaysJson: bufferDaysJson ?? this.bufferDaysJson,
      statusOverride: statusOverride ?? this.statusOverride,
      recurrenceRule: recurrenceRule ?? this.recurrenceRule,
      parentVersionId: parentVersionId ?? this.parentVersionId,
      estimatedCost: estimatedCost ?? this.estimatedCost,
      currency: currency ?? this.currency,
      costAmount: costAmount ?? this.costAmount,
      costCurrency: costCurrency ?? this.costCurrency,
      physicalLocation: physicalLocation ?? this.physicalLocation,
      custodyStatus: custodyStatus ?? this.custodyStatus,
      custodyHolder: custodyHolder ?? this.custodyHolder,
      custodyGivenAt: custodyGivenAt ?? this.custodyGivenAt,
      custodyReturnDue: custodyReturnDue ?? this.custodyReturnDue,
      customFieldsJson: customFieldsJson ?? this.customFieldsJson,
      notes: notes ?? this.notes,
      isInbox: isInbox ?? this.isInbox,
      folderId: folderId ?? this.folderId,
      isArchived: isArchived ?? this.isArchived,
      archivedAt: archivedAt ?? this.archivedAt,
      physicalStatus: physicalStatus ?? this.physicalStatus,
      inventoryCode: inventoryCode ?? this.inventoryCode,
      retentionUntil: retentionUntil ?? this.retentionUntil,
      isLocked: isLocked ?? this.isLocked,
      isPinnedOffline: isPinnedOffline ?? this.isPinnedOffline,
      autoRoutedRuleId: autoRoutedRuleId ?? this.autoRoutedRuleId,
      routingConfidence: routingConfidence ?? this.routingConfidence,
      routingConfirmed: routingConfirmed ?? this.routingConfirmed,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAt: deletedAt ?? this.deletedAt,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      fieldHlcsJson: fieldHlcsJson ?? this.fieldHlcsJson,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (workspaceId.present) {
      map['workspace_id'] = Variable<String>(workspaceId.value);
    }
    if (docType.present) {
      map['doc_type'] = Variable<String>(docType.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (docNumber.present) {
      map['doc_number'] = Variable<String>(docNumber.value);
    }
    if (externalNumber.present) {
      map['external_number'] = Variable<String>(externalNumber.value);
    }
    if (issuer.present) {
      map['issuer'] = Variable<String>(issuer.value);
    }
    if (ownerName.present) {
      map['owner_name'] = Variable<String>(ownerName.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (issueDate.present) {
      map['issue_date'] = Variable<int>(issueDate.value);
    }
    if (dueDate.present) {
      map['due_date'] = Variable<int>(dueDate.value);
    }
    if (leadTimeDays.present) {
      map['lead_time_days'] = Variable<int>(leadTimeDays.value);
    }
    if (isPerpetual.present) {
      map['is_perpetual'] = Variable<int>(isPerpetual.value);
    }
    if (deadlineMode.present) {
      map['deadline_mode'] = Variable<String>(deadlineMode.value);
    }
    if (workdaysCount.present) {
      map['workdays_count'] = Variable<int>(workdaysCount.value);
    }
    if (bufferDaysJson.present) {
      map['buffer_days_json'] = Variable<String>(bufferDaysJson.value);
    }
    if (statusOverride.present) {
      map['status_override'] = Variable<String>(statusOverride.value);
    }
    if (recurrenceRule.present) {
      map['recurrence_rule'] = Variable<String>(recurrenceRule.value);
    }
    if (parentVersionId.present) {
      map['parent_version_id'] = Variable<String>(parentVersionId.value);
    }
    if (estimatedCost.present) {
      map['estimated_cost'] = Variable<double>(estimatedCost.value);
    }
    if (currency.present) {
      map['currency'] = Variable<String>(currency.value);
    }
    if (costAmount.present) {
      map['cost_amount'] = Variable<double>(costAmount.value);
    }
    if (costCurrency.present) {
      map['cost_currency'] = Variable<String>(costCurrency.value);
    }
    if (physicalLocation.present) {
      map['physical_location'] = Variable<String>(physicalLocation.value);
    }
    if (custodyStatus.present) {
      map['custody_status'] = Variable<String>(custodyStatus.value);
    }
    if (custodyHolder.present) {
      map['custody_holder'] = Variable<String>(custodyHolder.value);
    }
    if (custodyGivenAt.present) {
      map['custody_given_at'] = Variable<int>(custodyGivenAt.value);
    }
    if (custodyReturnDue.present) {
      map['custody_return_due'] = Variable<int>(custodyReturnDue.value);
    }
    if (customFieldsJson.present) {
      map['custom_fields_json'] = Variable<String>(customFieldsJson.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (isInbox.present) {
      map['is_inbox'] = Variable<int>(isInbox.value);
    }
    if (folderId.present) {
      map['folder_id'] = Variable<String>(folderId.value);
    }
    if (isArchived.present) {
      map['is_archived'] = Variable<int>(isArchived.value);
    }
    if (archivedAt.present) {
      map['archived_at'] = Variable<int>(archivedAt.value);
    }
    if (physicalStatus.present) {
      map['physical_status'] = Variable<String>(physicalStatus.value);
    }
    if (inventoryCode.present) {
      map['inventory_code'] = Variable<String>(inventoryCode.value);
    }
    if (retentionUntil.present) {
      map['retention_until'] = Variable<int>(retentionUntil.value);
    }
    if (isLocked.present) {
      map['is_locked'] = Variable<int>(isLocked.value);
    }
    if (isPinnedOffline.present) {
      map['is_pinned_offline'] = Variable<int>(isPinnedOffline.value);
    }
    if (autoRoutedRuleId.present) {
      map['auto_routed_rule_id'] = Variable<String>(autoRoutedRuleId.value);
    }
    if (routingConfidence.present) {
      map['routing_confidence'] = Variable<double>(routingConfidence.value);
    }
    if (routingConfirmed.present) {
      map['routing_confirmed'] = Variable<int>(routingConfirmed.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (fieldHlcsJson.present) {
      map['field_hlcs_json'] = Variable<String>(fieldHlcsJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DocumentsCompanion(')
          ..write('id: $id, ')
          ..write('workspaceId: $workspaceId, ')
          ..write('docType: $docType, ')
          ..write('title: $title, ')
          ..write('docNumber: $docNumber, ')
          ..write('externalNumber: $externalNumber, ')
          ..write('issuer: $issuer, ')
          ..write('ownerName: $ownerName, ')
          ..write('category: $category, ')
          ..write('issueDate: $issueDate, ')
          ..write('dueDate: $dueDate, ')
          ..write('leadTimeDays: $leadTimeDays, ')
          ..write('isPerpetual: $isPerpetual, ')
          ..write('deadlineMode: $deadlineMode, ')
          ..write('workdaysCount: $workdaysCount, ')
          ..write('bufferDaysJson: $bufferDaysJson, ')
          ..write('statusOverride: $statusOverride, ')
          ..write('recurrenceRule: $recurrenceRule, ')
          ..write('parentVersionId: $parentVersionId, ')
          ..write('estimatedCost: $estimatedCost, ')
          ..write('currency: $currency, ')
          ..write('costAmount: $costAmount, ')
          ..write('costCurrency: $costCurrency, ')
          ..write('physicalLocation: $physicalLocation, ')
          ..write('custodyStatus: $custodyStatus, ')
          ..write('custodyHolder: $custodyHolder, ')
          ..write('custodyGivenAt: $custodyGivenAt, ')
          ..write('custodyReturnDue: $custodyReturnDue, ')
          ..write('customFieldsJson: $customFieldsJson, ')
          ..write('notes: $notes, ')
          ..write('isInbox: $isInbox, ')
          ..write('folderId: $folderId, ')
          ..write('isArchived: $isArchived, ')
          ..write('archivedAt: $archivedAt, ')
          ..write('physicalStatus: $physicalStatus, ')
          ..write('inventoryCode: $inventoryCode, ')
          ..write('retentionUntil: $retentionUntil, ')
          ..write('isLocked: $isLocked, ')
          ..write('isPinnedOffline: $isPinnedOffline, ')
          ..write('autoRoutedRuleId: $autoRoutedRuleId, ')
          ..write('routingConfidence: $routingConfidence, ')
          ..write('routingConfirmed: $routingConfirmed, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('fieldHlcsJson: $fieldHlcsJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ActionItemsTable extends ActionItems
    with TableInfo<$ActionItemsTable, ActionItem> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ActionItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _documentIdMeta = const VerificationMeta(
    'documentId',
  );
  @override
  late final GeneratedColumn<String> documentId = GeneratedColumn<String>(
    'document_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES documents (id)',
    ),
  );
  static const VerificationMeta _itemNumberMeta = const VerificationMeta(
    'itemNumber',
  );
  @override
  late final GeneratedColumn<String> itemNumber = GeneratedColumn<String>(
    'item_number',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _assigneeMeta = const VerificationMeta(
    'assignee',
  );
  @override
  late final GeneratedColumn<String> assignee = GeneratedColumn<String>(
    'assignee',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _originalDueDateMeta = const VerificationMeta(
    'originalDueDate',
  );
  @override
  late final GeneratedColumn<int> originalDueDate = GeneratedColumn<int>(
    'original_due_date',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dueDateMeta = const VerificationMeta(
    'dueDate',
  );
  @override
  late final GeneratedColumn<int> dueDate = GeneratedColumn<int>(
    'due_date',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _completedAtMeta = const VerificationMeta(
    'completedAt',
  );
  @override
  late final GeneratedColumn<int> completedAt = GeneratedColumn<int>(
    'completed_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fieldHlcsJsonMeta = const VerificationMeta(
    'fieldHlcsJson',
  );
  @override
  late final GeneratedColumn<String> fieldHlcsJson = GeneratedColumn<String>(
    'field_hlcs_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    documentId,
    itemNumber,
    description,
    assignee,
    originalDueDate,
    dueDate,
    status,
    completedAt,
    notes,
    sortOrder,
    isDeleted,
    deletedAt,
    hlcUpdatedAt,
    originDeviceId,
    fieldHlcsJson,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'action_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<ActionItem> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('document_id')) {
      context.handle(
        _documentIdMeta,
        documentId.isAcceptableOrUnknown(data['document_id']!, _documentIdMeta),
      );
    } else if (isInserting) {
      context.missing(_documentIdMeta);
    }
    if (data.containsKey('item_number')) {
      context.handle(
        _itemNumberMeta,
        itemNumber.isAcceptableOrUnknown(data['item_number']!, _itemNumberMeta),
      );
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_descriptionMeta);
    }
    if (data.containsKey('assignee')) {
      context.handle(
        _assigneeMeta,
        assignee.isAcceptableOrUnknown(data['assignee']!, _assigneeMeta),
      );
    }
    if (data.containsKey('original_due_date')) {
      context.handle(
        _originalDueDateMeta,
        originalDueDate.isAcceptableOrUnknown(
          data['original_due_date']!,
          _originalDueDateMeta,
        ),
      );
    }
    if (data.containsKey('due_date')) {
      context.handle(
        _dueDateMeta,
        dueDate.isAcceptableOrUnknown(data['due_date']!, _dueDateMeta),
      );
    } else if (isInserting) {
      context.missing(_dueDateMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('completed_at')) {
      context.handle(
        _completedAtMeta,
        completedAt.isAcceptableOrUnknown(
          data['completed_at']!,
          _completedAtMeta,
        ),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('field_hlcs_json')) {
      context.handle(
        _fieldHlcsJsonMeta,
        fieldHlcsJson.isAcceptableOrUnknown(
          data['field_hlcs_json']!,
          _fieldHlcsJsonMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ActionItem map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ActionItem(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      documentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}document_id'],
      )!,
      itemNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_number'],
      ),
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      assignee: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}assignee'],
      ),
      originalDueDate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}original_due_date'],
      ),
      dueDate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}due_date'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      completedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}completed_at'],
      ),
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      fieldHlcsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}field_hlcs_json'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ActionItemsTable createAlias(String alias) {
    return $ActionItemsTable(attachedDatabase, alias);
  }
}

class ActionItem extends DataClass implements Insertable<ActionItem> {
  final String id;
  final String documentId;
  final String? itemNumber;
  final String description;
  final String? assignee;
  final int? originalDueDate;
  final int dueDate;
  final String status;
  final int? completedAt;
  final String? notes;
  final int sortOrder;
  final int isDeleted;
  final int? deletedAt;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final String fieldHlcsJson;
  final int updatedAt;
  const ActionItem({
    required this.id,
    required this.documentId,
    this.itemNumber,
    required this.description,
    this.assignee,
    this.originalDueDate,
    required this.dueDate,
    required this.status,
    this.completedAt,
    this.notes,
    required this.sortOrder,
    required this.isDeleted,
    this.deletedAt,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.fieldHlcsJson,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['document_id'] = Variable<String>(documentId);
    if (!nullToAbsent || itemNumber != null) {
      map['item_number'] = Variable<String>(itemNumber);
    }
    map['description'] = Variable<String>(description);
    if (!nullToAbsent || assignee != null) {
      map['assignee'] = Variable<String>(assignee);
    }
    if (!nullToAbsent || originalDueDate != null) {
      map['original_due_date'] = Variable<int>(originalDueDate);
    }
    map['due_date'] = Variable<int>(dueDate);
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || completedAt != null) {
      map['completed_at'] = Variable<int>(completedAt);
    }
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['sort_order'] = Variable<int>(sortOrder);
    map['is_deleted'] = Variable<int>(isDeleted);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['field_hlcs_json'] = Variable<String>(fieldHlcsJson);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  ActionItemsCompanion toCompanion(bool nullToAbsent) {
    return ActionItemsCompanion(
      id: Value(id),
      documentId: Value(documentId),
      itemNumber: itemNumber == null && nullToAbsent
          ? const Value.absent()
          : Value(itemNumber),
      description: Value(description),
      assignee: assignee == null && nullToAbsent
          ? const Value.absent()
          : Value(assignee),
      originalDueDate: originalDueDate == null && nullToAbsent
          ? const Value.absent()
          : Value(originalDueDate),
      dueDate: Value(dueDate),
      status: Value(status),
      completedAt: completedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(completedAt),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      sortOrder: Value(sortOrder),
      isDeleted: Value(isDeleted),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      fieldHlcsJson: Value(fieldHlcsJson),
      updatedAt: Value(updatedAt),
    );
  }

  factory ActionItem.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ActionItem(
      id: serializer.fromJson<String>(json['id']),
      documentId: serializer.fromJson<String>(json['documentId']),
      itemNumber: serializer.fromJson<String?>(json['itemNumber']),
      description: serializer.fromJson<String>(json['description']),
      assignee: serializer.fromJson<String?>(json['assignee']),
      originalDueDate: serializer.fromJson<int?>(json['originalDueDate']),
      dueDate: serializer.fromJson<int>(json['dueDate']),
      status: serializer.fromJson<String>(json['status']),
      completedAt: serializer.fromJson<int?>(json['completedAt']),
      notes: serializer.fromJson<String?>(json['notes']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      fieldHlcsJson: serializer.fromJson<String>(json['fieldHlcsJson']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'documentId': serializer.toJson<String>(documentId),
      'itemNumber': serializer.toJson<String?>(itemNumber),
      'description': serializer.toJson<String>(description),
      'assignee': serializer.toJson<String?>(assignee),
      'originalDueDate': serializer.toJson<int?>(originalDueDate),
      'dueDate': serializer.toJson<int>(dueDate),
      'status': serializer.toJson<String>(status),
      'completedAt': serializer.toJson<int?>(completedAt),
      'notes': serializer.toJson<String?>(notes),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'fieldHlcsJson': serializer.toJson<String>(fieldHlcsJson),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  ActionItem copyWith({
    String? id,
    String? documentId,
    Value<String?> itemNumber = const Value.absent(),
    String? description,
    Value<String?> assignee = const Value.absent(),
    Value<int?> originalDueDate = const Value.absent(),
    int? dueDate,
    String? status,
    Value<int?> completedAt = const Value.absent(),
    Value<String?> notes = const Value.absent(),
    int? sortOrder,
    int? isDeleted,
    Value<int?> deletedAt = const Value.absent(),
    String? hlcUpdatedAt,
    String? originDeviceId,
    String? fieldHlcsJson,
    int? updatedAt,
  }) => ActionItem(
    id: id ?? this.id,
    documentId: documentId ?? this.documentId,
    itemNumber: itemNumber.present ? itemNumber.value : this.itemNumber,
    description: description ?? this.description,
    assignee: assignee.present ? assignee.value : this.assignee,
    originalDueDate: originalDueDate.present
        ? originalDueDate.value
        : this.originalDueDate,
    dueDate: dueDate ?? this.dueDate,
    status: status ?? this.status,
    completedAt: completedAt.present ? completedAt.value : this.completedAt,
    notes: notes.present ? notes.value : this.notes,
    sortOrder: sortOrder ?? this.sortOrder,
    isDeleted: isDeleted ?? this.isDeleted,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    fieldHlcsJson: fieldHlcsJson ?? this.fieldHlcsJson,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  ActionItem copyWithCompanion(ActionItemsCompanion data) {
    return ActionItem(
      id: data.id.present ? data.id.value : this.id,
      documentId: data.documentId.present
          ? data.documentId.value
          : this.documentId,
      itemNumber: data.itemNumber.present
          ? data.itemNumber.value
          : this.itemNumber,
      description: data.description.present
          ? data.description.value
          : this.description,
      assignee: data.assignee.present ? data.assignee.value : this.assignee,
      originalDueDate: data.originalDueDate.present
          ? data.originalDueDate.value
          : this.originalDueDate,
      dueDate: data.dueDate.present ? data.dueDate.value : this.dueDate,
      status: data.status.present ? data.status.value : this.status,
      completedAt: data.completedAt.present
          ? data.completedAt.value
          : this.completedAt,
      notes: data.notes.present ? data.notes.value : this.notes,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      fieldHlcsJson: data.fieldHlcsJson.present
          ? data.fieldHlcsJson.value
          : this.fieldHlcsJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ActionItem(')
          ..write('id: $id, ')
          ..write('documentId: $documentId, ')
          ..write('itemNumber: $itemNumber, ')
          ..write('description: $description, ')
          ..write('assignee: $assignee, ')
          ..write('originalDueDate: $originalDueDate, ')
          ..write('dueDate: $dueDate, ')
          ..write('status: $status, ')
          ..write('completedAt: $completedAt, ')
          ..write('notes: $notes, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('fieldHlcsJson: $fieldHlcsJson, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    documentId,
    itemNumber,
    description,
    assignee,
    originalDueDate,
    dueDate,
    status,
    completedAt,
    notes,
    sortOrder,
    isDeleted,
    deletedAt,
    hlcUpdatedAt,
    originDeviceId,
    fieldHlcsJson,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ActionItem &&
          other.id == this.id &&
          other.documentId == this.documentId &&
          other.itemNumber == this.itemNumber &&
          other.description == this.description &&
          other.assignee == this.assignee &&
          other.originalDueDate == this.originalDueDate &&
          other.dueDate == this.dueDate &&
          other.status == this.status &&
          other.completedAt == this.completedAt &&
          other.notes == this.notes &&
          other.sortOrder == this.sortOrder &&
          other.isDeleted == this.isDeleted &&
          other.deletedAt == this.deletedAt &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.fieldHlcsJson == this.fieldHlcsJson &&
          other.updatedAt == this.updatedAt);
}

class ActionItemsCompanion extends UpdateCompanion<ActionItem> {
  final Value<String> id;
  final Value<String> documentId;
  final Value<String?> itemNumber;
  final Value<String> description;
  final Value<String?> assignee;
  final Value<int?> originalDueDate;
  final Value<int> dueDate;
  final Value<String> status;
  final Value<int?> completedAt;
  final Value<String?> notes;
  final Value<int> sortOrder;
  final Value<int> isDeleted;
  final Value<int?> deletedAt;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<String> fieldHlcsJson;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const ActionItemsCompanion({
    this.id = const Value.absent(),
    this.documentId = const Value.absent(),
    this.itemNumber = const Value.absent(),
    this.description = const Value.absent(),
    this.assignee = const Value.absent(),
    this.originalDueDate = const Value.absent(),
    this.dueDate = const Value.absent(),
    this.status = const Value.absent(),
    this.completedAt = const Value.absent(),
    this.notes = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.fieldHlcsJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ActionItemsCompanion.insert({
    required String id,
    required String documentId,
    this.itemNumber = const Value.absent(),
    required String description,
    this.assignee = const Value.absent(),
    this.originalDueDate = const Value.absent(),
    required int dueDate,
    this.status = const Value.absent(),
    this.completedAt = const Value.absent(),
    this.notes = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.deletedAt = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    this.fieldHlcsJson = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       documentId = Value(documentId),
       description = Value(description),
       dueDate = Value(dueDate),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       updatedAt = Value(updatedAt);
  static Insertable<ActionItem> custom({
    Expression<String>? id,
    Expression<String>? documentId,
    Expression<String>? itemNumber,
    Expression<String>? description,
    Expression<String>? assignee,
    Expression<int>? originalDueDate,
    Expression<int>? dueDate,
    Expression<String>? status,
    Expression<int>? completedAt,
    Expression<String>? notes,
    Expression<int>? sortOrder,
    Expression<int>? isDeleted,
    Expression<int>? deletedAt,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<String>? fieldHlcsJson,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (documentId != null) 'document_id': documentId,
      if (itemNumber != null) 'item_number': itemNumber,
      if (description != null) 'description': description,
      if (assignee != null) 'assignee': assignee,
      if (originalDueDate != null) 'original_due_date': originalDueDate,
      if (dueDate != null) 'due_date': dueDate,
      if (status != null) 'status': status,
      if (completedAt != null) 'completed_at': completedAt,
      if (notes != null) 'notes': notes,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (fieldHlcsJson != null) 'field_hlcs_json': fieldHlcsJson,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ActionItemsCompanion copyWith({
    Value<String>? id,
    Value<String>? documentId,
    Value<String?>? itemNumber,
    Value<String>? description,
    Value<String?>? assignee,
    Value<int?>? originalDueDate,
    Value<int>? dueDate,
    Value<String>? status,
    Value<int?>? completedAt,
    Value<String?>? notes,
    Value<int>? sortOrder,
    Value<int>? isDeleted,
    Value<int?>? deletedAt,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<String>? fieldHlcsJson,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return ActionItemsCompanion(
      id: id ?? this.id,
      documentId: documentId ?? this.documentId,
      itemNumber: itemNumber ?? this.itemNumber,
      description: description ?? this.description,
      assignee: assignee ?? this.assignee,
      originalDueDate: originalDueDate ?? this.originalDueDate,
      dueDate: dueDate ?? this.dueDate,
      status: status ?? this.status,
      completedAt: completedAt ?? this.completedAt,
      notes: notes ?? this.notes,
      sortOrder: sortOrder ?? this.sortOrder,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAt: deletedAt ?? this.deletedAt,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      fieldHlcsJson: fieldHlcsJson ?? this.fieldHlcsJson,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (documentId.present) {
      map['document_id'] = Variable<String>(documentId.value);
    }
    if (itemNumber.present) {
      map['item_number'] = Variable<String>(itemNumber.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (assignee.present) {
      map['assignee'] = Variable<String>(assignee.value);
    }
    if (originalDueDate.present) {
      map['original_due_date'] = Variable<int>(originalDueDate.value);
    }
    if (dueDate.present) {
      map['due_date'] = Variable<int>(dueDate.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (completedAt.present) {
      map['completed_at'] = Variable<int>(completedAt.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (fieldHlcsJson.present) {
      map['field_hlcs_json'] = Variable<String>(fieldHlcsJson.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ActionItemsCompanion(')
          ..write('id: $id, ')
          ..write('documentId: $documentId, ')
          ..write('itemNumber: $itemNumber, ')
          ..write('description: $description, ')
          ..write('assignee: $assignee, ')
          ..write('originalDueDate: $originalDueDate, ')
          ..write('dueDate: $dueDate, ')
          ..write('status: $status, ')
          ..write('completedAt: $completedAt, ')
          ..write('notes: $notes, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('fieldHlcsJson: $fieldHlcsJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AttachmentsTable extends Attachments
    with TableInfo<$AttachmentsTable, Attachment> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AttachmentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _documentIdMeta = const VerificationMeta(
    'documentId',
  );
  @override
  late final GeneratedColumn<String> documentId = GeneratedColumn<String>(
    'document_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES documents (id)',
    ),
  );
  static const VerificationMeta _actionItemIdMeta = const VerificationMeta(
    'actionItemId',
  );
  @override
  late final GeneratedColumn<String> actionItemId = GeneratedColumn<String>(
    'action_item_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES action_items (id)',
    ),
  );
  static const VerificationMeta _roleMeta = const VerificationMeta('role');
  @override
  late final GeneratedColumn<String> role = GeneratedColumn<String>(
    'role',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('primary'),
  );
  static const VerificationMeta _parentAttachmentIdMeta =
      const VerificationMeta('parentAttachmentId');
  @override
  late final GeneratedColumn<String> parentAttachmentId =
      GeneratedColumn<String>(
        'parent_attachment_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES attachments (id) ON DELETE CASCADE',
        ),
      );
  static const VerificationMeta _originalFilenameMeta = const VerificationMeta(
    'originalFilename',
  );
  @override
  late final GeneratedColumn<String> originalFilename = GeneratedColumn<String>(
    'original_filename',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mimeTypeMeta = const VerificationMeta(
    'mimeType',
  );
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
    'mime_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeBytesMeta = const VerificationMeta(
    'sizeBytes',
  );
  @override
  late final GeneratedColumn<int> sizeBytes = GeneratedColumn<int>(
    'size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageCountMeta = const VerificationMeta(
    'pageCount',
  );
  @override
  late final GeneratedColumn<int> pageCount = GeneratedColumn<int>(
    'page_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _blobUuidMeta = const VerificationMeta(
    'blobUuid',
  );
  @override
  late final GeneratedColumn<String> blobUuid = GeneratedColumn<String>(
    'blob_uuid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _thumbBlobUuidMeta = const VerificationMeta(
    'thumbBlobUuid',
  );
  @override
  late final GeneratedColumn<String> thumbBlobUuid = GeneratedColumn<String>(
    'thumb_blob_uuid',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _thumbNonceB64Meta = const VerificationMeta(
    'thumbNonceB64',
  );
  @override
  late final GeneratedColumn<String> thumbNonceB64 = GeneratedColumn<String>(
    'thumb_nonce_b64',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nonceB64Meta = const VerificationMeta(
    'nonceB64',
  );
  @override
  late final GeneratedColumn<String> nonceB64 = GeneratedColumn<String>(
    'nonce_b64',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sha256HashMeta = const VerificationMeta(
    'sha256Hash',
  );
  @override
  late final GeneratedColumn<String> sha256Hash = GeneratedColumn<String>(
    'sha256_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localStateMeta = const VerificationMeta(
    'localState',
  );
  @override
  late final GeneratedColumn<String> localState = GeneratedColumn<String>(
    'local_state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('available'),
  );
  static const VerificationMeta _isCachedLocallyMeta = const VerificationMeta(
    'isCachedLocally',
  );
  @override
  late final GeneratedColumn<int> isCachedLocally = GeneratedColumn<int>(
    'is_cached_locally',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _syncedToPrimaryMeta = const VerificationMeta(
    'syncedToPrimary',
  );
  @override
  late final GeneratedColumn<int> syncedToPrimary = GeneratedColumn<int>(
    'synced_to_primary',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastAccessedAtMeta = const VerificationMeta(
    'lastAccessedAt',
  );
  @override
  late final GeneratedColumn<int> lastAccessedAt = GeneratedColumn<int>(
    'last_accessed_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _ocrStatusMeta = const VerificationMeta(
    'ocrStatus',
  );
  @override
  late final GeneratedColumn<String> ocrStatus = GeneratedColumn<String>(
    'ocr_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _ocrQualityScoreMeta = const VerificationMeta(
    'ocrQualityScore',
  );
  @override
  late final GeneratedColumn<int> ocrQualityScore = GeneratedColumn<int>(
    'ocr_quality_score',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _ocrTextGzMeta = const VerificationMeta(
    'ocrTextGz',
  );
  @override
  late final GeneratedColumn<Uint8List> ocrTextGz = GeneratedColumn<Uint8List>(
    'ocr_text_gz',
    aliasedName,
    true,
    type: DriftSqlType.blob,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    documentId,
    actionItemId,
    role,
    parentAttachmentId,
    originalFilename,
    mimeType,
    sizeBytes,
    pageCount,
    blobUuid,
    thumbBlobUuid,
    thumbNonceB64,
    nonceB64,
    sha256Hash,
    localState,
    isCachedLocally,
    syncedToPrimary,
    lastAccessedAt,
    ocrStatus,
    ocrQualityScore,
    ocrTextGz,
    sortOrder,
    isDeleted,
    deletedAt,
    hlcUpdatedAt,
    originDeviceId,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'attachments';
  @override
  VerificationContext validateIntegrity(
    Insertable<Attachment> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('document_id')) {
      context.handle(
        _documentIdMeta,
        documentId.isAcceptableOrUnknown(data['document_id']!, _documentIdMeta),
      );
    } else if (isInserting) {
      context.missing(_documentIdMeta);
    }
    if (data.containsKey('action_item_id')) {
      context.handle(
        _actionItemIdMeta,
        actionItemId.isAcceptableOrUnknown(
          data['action_item_id']!,
          _actionItemIdMeta,
        ),
      );
    }
    if (data.containsKey('role')) {
      context.handle(
        _roleMeta,
        role.isAcceptableOrUnknown(data['role']!, _roleMeta),
      );
    }
    if (data.containsKey('parent_attachment_id')) {
      context.handle(
        _parentAttachmentIdMeta,
        parentAttachmentId.isAcceptableOrUnknown(
          data['parent_attachment_id']!,
          _parentAttachmentIdMeta,
        ),
      );
    }
    if (data.containsKey('original_filename')) {
      context.handle(
        _originalFilenameMeta,
        originalFilename.isAcceptableOrUnknown(
          data['original_filename']!,
          _originalFilenameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originalFilenameMeta);
    }
    if (data.containsKey('mime_type')) {
      context.handle(
        _mimeTypeMeta,
        mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_mimeTypeMeta);
    }
    if (data.containsKey('size_bytes')) {
      context.handle(
        _sizeBytesMeta,
        sizeBytes.isAcceptableOrUnknown(data['size_bytes']!, _sizeBytesMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeBytesMeta);
    }
    if (data.containsKey('page_count')) {
      context.handle(
        _pageCountMeta,
        pageCount.isAcceptableOrUnknown(data['page_count']!, _pageCountMeta),
      );
    }
    if (data.containsKey('blob_uuid')) {
      context.handle(
        _blobUuidMeta,
        blobUuid.isAcceptableOrUnknown(data['blob_uuid']!, _blobUuidMeta),
      );
    } else if (isInserting) {
      context.missing(_blobUuidMeta);
    }
    if (data.containsKey('thumb_blob_uuid')) {
      context.handle(
        _thumbBlobUuidMeta,
        thumbBlobUuid.isAcceptableOrUnknown(
          data['thumb_blob_uuid']!,
          _thumbBlobUuidMeta,
        ),
      );
    }
    if (data.containsKey('thumb_nonce_b64')) {
      context.handle(
        _thumbNonceB64Meta,
        thumbNonceB64.isAcceptableOrUnknown(
          data['thumb_nonce_b64']!,
          _thumbNonceB64Meta,
        ),
      );
    }
    if (data.containsKey('nonce_b64')) {
      context.handle(
        _nonceB64Meta,
        nonceB64.isAcceptableOrUnknown(data['nonce_b64']!, _nonceB64Meta),
      );
    } else if (isInserting) {
      context.missing(_nonceB64Meta);
    }
    if (data.containsKey('sha256_hash')) {
      context.handle(
        _sha256HashMeta,
        sha256Hash.isAcceptableOrUnknown(data['sha256_hash']!, _sha256HashMeta),
      );
    } else if (isInserting) {
      context.missing(_sha256HashMeta);
    }
    if (data.containsKey('local_state')) {
      context.handle(
        _localStateMeta,
        localState.isAcceptableOrUnknown(data['local_state']!, _localStateMeta),
      );
    }
    if (data.containsKey('is_cached_locally')) {
      context.handle(
        _isCachedLocallyMeta,
        isCachedLocally.isAcceptableOrUnknown(
          data['is_cached_locally']!,
          _isCachedLocallyMeta,
        ),
      );
    }
    if (data.containsKey('synced_to_primary')) {
      context.handle(
        _syncedToPrimaryMeta,
        syncedToPrimary.isAcceptableOrUnknown(
          data['synced_to_primary']!,
          _syncedToPrimaryMeta,
        ),
      );
    }
    if (data.containsKey('last_accessed_at')) {
      context.handle(
        _lastAccessedAtMeta,
        lastAccessedAt.isAcceptableOrUnknown(
          data['last_accessed_at']!,
          _lastAccessedAtMeta,
        ),
      );
    }
    if (data.containsKey('ocr_status')) {
      context.handle(
        _ocrStatusMeta,
        ocrStatus.isAcceptableOrUnknown(data['ocr_status']!, _ocrStatusMeta),
      );
    }
    if (data.containsKey('ocr_quality_score')) {
      context.handle(
        _ocrQualityScoreMeta,
        ocrQualityScore.isAcceptableOrUnknown(
          data['ocr_quality_score']!,
          _ocrQualityScoreMeta,
        ),
      );
    }
    if (data.containsKey('ocr_text_gz')) {
      context.handle(
        _ocrTextGzMeta,
        ocrTextGz.isAcceptableOrUnknown(data['ocr_text_gz']!, _ocrTextGzMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Attachment map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Attachment(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      documentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}document_id'],
      )!,
      actionItemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}action_item_id'],
      ),
      role: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}role'],
      )!,
      parentAttachmentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parent_attachment_id'],
      ),
      originalFilename: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}original_filename'],
      )!,
      mimeType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime_type'],
      )!,
      sizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size_bytes'],
      )!,
      pageCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_count'],
      )!,
      blobUuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}blob_uuid'],
      )!,
      thumbBlobUuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thumb_blob_uuid'],
      ),
      thumbNonceB64: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thumb_nonce_b64'],
      ),
      nonceB64: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}nonce_b64'],
      )!,
      sha256Hash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sha256_hash'],
      )!,
      localState: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_state'],
      )!,
      isCachedLocally: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_cached_locally'],
      )!,
      syncedToPrimary: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_to_primary'],
      )!,
      lastAccessedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_accessed_at'],
      ),
      ocrStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ocr_status'],
      )!,
      ocrQualityScore: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}ocr_quality_score'],
      ),
      ocrTextGz: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}ocr_text_gz'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $AttachmentsTable createAlias(String alias) {
    return $AttachmentsTable(attachedDatabase, alias);
  }
}

class Attachment extends DataClass implements Insertable<Attachment> {
  final String id;
  final String documentId;
  final String? actionItemId;
  final String role;
  final String? parentAttachmentId;
  final String originalFilename;
  final String mimeType;
  final int sizeBytes;
  final int pageCount;
  final String blobUuid;
  final String? thumbBlobUuid;
  final String? thumbNonceB64;
  final String nonceB64;
  final String sha256Hash;
  final String localState;
  final int isCachedLocally;
  final int syncedToPrimary;
  final int? lastAccessedAt;
  final String ocrStatus;
  final int? ocrQualityScore;
  final Uint8List? ocrTextGz;
  final int sortOrder;
  final int isDeleted;
  final int? deletedAt;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final int createdAt;
  const Attachment({
    required this.id,
    required this.documentId,
    this.actionItemId,
    required this.role,
    this.parentAttachmentId,
    required this.originalFilename,
    required this.mimeType,
    required this.sizeBytes,
    required this.pageCount,
    required this.blobUuid,
    this.thumbBlobUuid,
    this.thumbNonceB64,
    required this.nonceB64,
    required this.sha256Hash,
    required this.localState,
    required this.isCachedLocally,
    required this.syncedToPrimary,
    this.lastAccessedAt,
    required this.ocrStatus,
    this.ocrQualityScore,
    this.ocrTextGz,
    required this.sortOrder,
    required this.isDeleted,
    this.deletedAt,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['document_id'] = Variable<String>(documentId);
    if (!nullToAbsent || actionItemId != null) {
      map['action_item_id'] = Variable<String>(actionItemId);
    }
    map['role'] = Variable<String>(role);
    if (!nullToAbsent || parentAttachmentId != null) {
      map['parent_attachment_id'] = Variable<String>(parentAttachmentId);
    }
    map['original_filename'] = Variable<String>(originalFilename);
    map['mime_type'] = Variable<String>(mimeType);
    map['size_bytes'] = Variable<int>(sizeBytes);
    map['page_count'] = Variable<int>(pageCount);
    map['blob_uuid'] = Variable<String>(blobUuid);
    if (!nullToAbsent || thumbBlobUuid != null) {
      map['thumb_blob_uuid'] = Variable<String>(thumbBlobUuid);
    }
    if (!nullToAbsent || thumbNonceB64 != null) {
      map['thumb_nonce_b64'] = Variable<String>(thumbNonceB64);
    }
    map['nonce_b64'] = Variable<String>(nonceB64);
    map['sha256_hash'] = Variable<String>(sha256Hash);
    map['local_state'] = Variable<String>(localState);
    map['is_cached_locally'] = Variable<int>(isCachedLocally);
    map['synced_to_primary'] = Variable<int>(syncedToPrimary);
    if (!nullToAbsent || lastAccessedAt != null) {
      map['last_accessed_at'] = Variable<int>(lastAccessedAt);
    }
    map['ocr_status'] = Variable<String>(ocrStatus);
    if (!nullToAbsent || ocrQualityScore != null) {
      map['ocr_quality_score'] = Variable<int>(ocrQualityScore);
    }
    if (!nullToAbsent || ocrTextGz != null) {
      map['ocr_text_gz'] = Variable<Uint8List>(ocrTextGz);
    }
    map['sort_order'] = Variable<int>(sortOrder);
    map['is_deleted'] = Variable<int>(isDeleted);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  AttachmentsCompanion toCompanion(bool nullToAbsent) {
    return AttachmentsCompanion(
      id: Value(id),
      documentId: Value(documentId),
      actionItemId: actionItemId == null && nullToAbsent
          ? const Value.absent()
          : Value(actionItemId),
      role: Value(role),
      parentAttachmentId: parentAttachmentId == null && nullToAbsent
          ? const Value.absent()
          : Value(parentAttachmentId),
      originalFilename: Value(originalFilename),
      mimeType: Value(mimeType),
      sizeBytes: Value(sizeBytes),
      pageCount: Value(pageCount),
      blobUuid: Value(blobUuid),
      thumbBlobUuid: thumbBlobUuid == null && nullToAbsent
          ? const Value.absent()
          : Value(thumbBlobUuid),
      thumbNonceB64: thumbNonceB64 == null && nullToAbsent
          ? const Value.absent()
          : Value(thumbNonceB64),
      nonceB64: Value(nonceB64),
      sha256Hash: Value(sha256Hash),
      localState: Value(localState),
      isCachedLocally: Value(isCachedLocally),
      syncedToPrimary: Value(syncedToPrimary),
      lastAccessedAt: lastAccessedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastAccessedAt),
      ocrStatus: Value(ocrStatus),
      ocrQualityScore: ocrQualityScore == null && nullToAbsent
          ? const Value.absent()
          : Value(ocrQualityScore),
      ocrTextGz: ocrTextGz == null && nullToAbsent
          ? const Value.absent()
          : Value(ocrTextGz),
      sortOrder: Value(sortOrder),
      isDeleted: Value(isDeleted),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      createdAt: Value(createdAt),
    );
  }

  factory Attachment.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Attachment(
      id: serializer.fromJson<String>(json['id']),
      documentId: serializer.fromJson<String>(json['documentId']),
      actionItemId: serializer.fromJson<String?>(json['actionItemId']),
      role: serializer.fromJson<String>(json['role']),
      parentAttachmentId: serializer.fromJson<String?>(
        json['parentAttachmentId'],
      ),
      originalFilename: serializer.fromJson<String>(json['originalFilename']),
      mimeType: serializer.fromJson<String>(json['mimeType']),
      sizeBytes: serializer.fromJson<int>(json['sizeBytes']),
      pageCount: serializer.fromJson<int>(json['pageCount']),
      blobUuid: serializer.fromJson<String>(json['blobUuid']),
      thumbBlobUuid: serializer.fromJson<String?>(json['thumbBlobUuid']),
      thumbNonceB64: serializer.fromJson<String?>(json['thumbNonceB64']),
      nonceB64: serializer.fromJson<String>(json['nonceB64']),
      sha256Hash: serializer.fromJson<String>(json['sha256Hash']),
      localState: serializer.fromJson<String>(json['localState']),
      isCachedLocally: serializer.fromJson<int>(json['isCachedLocally']),
      syncedToPrimary: serializer.fromJson<int>(json['syncedToPrimary']),
      lastAccessedAt: serializer.fromJson<int?>(json['lastAccessedAt']),
      ocrStatus: serializer.fromJson<String>(json['ocrStatus']),
      ocrQualityScore: serializer.fromJson<int?>(json['ocrQualityScore']),
      ocrTextGz: serializer.fromJson<Uint8List?>(json['ocrTextGz']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'documentId': serializer.toJson<String>(documentId),
      'actionItemId': serializer.toJson<String?>(actionItemId),
      'role': serializer.toJson<String>(role),
      'parentAttachmentId': serializer.toJson<String?>(parentAttachmentId),
      'originalFilename': serializer.toJson<String>(originalFilename),
      'mimeType': serializer.toJson<String>(mimeType),
      'sizeBytes': serializer.toJson<int>(sizeBytes),
      'pageCount': serializer.toJson<int>(pageCount),
      'blobUuid': serializer.toJson<String>(blobUuid),
      'thumbBlobUuid': serializer.toJson<String?>(thumbBlobUuid),
      'thumbNonceB64': serializer.toJson<String?>(thumbNonceB64),
      'nonceB64': serializer.toJson<String>(nonceB64),
      'sha256Hash': serializer.toJson<String>(sha256Hash),
      'localState': serializer.toJson<String>(localState),
      'isCachedLocally': serializer.toJson<int>(isCachedLocally),
      'syncedToPrimary': serializer.toJson<int>(syncedToPrimary),
      'lastAccessedAt': serializer.toJson<int?>(lastAccessedAt),
      'ocrStatus': serializer.toJson<String>(ocrStatus),
      'ocrQualityScore': serializer.toJson<int?>(ocrQualityScore),
      'ocrTextGz': serializer.toJson<Uint8List?>(ocrTextGz),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  Attachment copyWith({
    String? id,
    String? documentId,
    Value<String?> actionItemId = const Value.absent(),
    String? role,
    Value<String?> parentAttachmentId = const Value.absent(),
    String? originalFilename,
    String? mimeType,
    int? sizeBytes,
    int? pageCount,
    String? blobUuid,
    Value<String?> thumbBlobUuid = const Value.absent(),
    Value<String?> thumbNonceB64 = const Value.absent(),
    String? nonceB64,
    String? sha256Hash,
    String? localState,
    int? isCachedLocally,
    int? syncedToPrimary,
    Value<int?> lastAccessedAt = const Value.absent(),
    String? ocrStatus,
    Value<int?> ocrQualityScore = const Value.absent(),
    Value<Uint8List?> ocrTextGz = const Value.absent(),
    int? sortOrder,
    int? isDeleted,
    Value<int?> deletedAt = const Value.absent(),
    String? hlcUpdatedAt,
    String? originDeviceId,
    int? createdAt,
  }) => Attachment(
    id: id ?? this.id,
    documentId: documentId ?? this.documentId,
    actionItemId: actionItemId.present ? actionItemId.value : this.actionItemId,
    role: role ?? this.role,
    parentAttachmentId: parentAttachmentId.present
        ? parentAttachmentId.value
        : this.parentAttachmentId,
    originalFilename: originalFilename ?? this.originalFilename,
    mimeType: mimeType ?? this.mimeType,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    pageCount: pageCount ?? this.pageCount,
    blobUuid: blobUuid ?? this.blobUuid,
    thumbBlobUuid: thumbBlobUuid.present
        ? thumbBlobUuid.value
        : this.thumbBlobUuid,
    thumbNonceB64: thumbNonceB64.present
        ? thumbNonceB64.value
        : this.thumbNonceB64,
    nonceB64: nonceB64 ?? this.nonceB64,
    sha256Hash: sha256Hash ?? this.sha256Hash,
    localState: localState ?? this.localState,
    isCachedLocally: isCachedLocally ?? this.isCachedLocally,
    syncedToPrimary: syncedToPrimary ?? this.syncedToPrimary,
    lastAccessedAt: lastAccessedAt.present
        ? lastAccessedAt.value
        : this.lastAccessedAt,
    ocrStatus: ocrStatus ?? this.ocrStatus,
    ocrQualityScore: ocrQualityScore.present
        ? ocrQualityScore.value
        : this.ocrQualityScore,
    ocrTextGz: ocrTextGz.present ? ocrTextGz.value : this.ocrTextGz,
    sortOrder: sortOrder ?? this.sortOrder,
    isDeleted: isDeleted ?? this.isDeleted,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    createdAt: createdAt ?? this.createdAt,
  );
  Attachment copyWithCompanion(AttachmentsCompanion data) {
    return Attachment(
      id: data.id.present ? data.id.value : this.id,
      documentId: data.documentId.present
          ? data.documentId.value
          : this.documentId,
      actionItemId: data.actionItemId.present
          ? data.actionItemId.value
          : this.actionItemId,
      role: data.role.present ? data.role.value : this.role,
      parentAttachmentId: data.parentAttachmentId.present
          ? data.parentAttachmentId.value
          : this.parentAttachmentId,
      originalFilename: data.originalFilename.present
          ? data.originalFilename.value
          : this.originalFilename,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      sizeBytes: data.sizeBytes.present ? data.sizeBytes.value : this.sizeBytes,
      pageCount: data.pageCount.present ? data.pageCount.value : this.pageCount,
      blobUuid: data.blobUuid.present ? data.blobUuid.value : this.blobUuid,
      thumbBlobUuid: data.thumbBlobUuid.present
          ? data.thumbBlobUuid.value
          : this.thumbBlobUuid,
      thumbNonceB64: data.thumbNonceB64.present
          ? data.thumbNonceB64.value
          : this.thumbNonceB64,
      nonceB64: data.nonceB64.present ? data.nonceB64.value : this.nonceB64,
      sha256Hash: data.sha256Hash.present
          ? data.sha256Hash.value
          : this.sha256Hash,
      localState: data.localState.present
          ? data.localState.value
          : this.localState,
      isCachedLocally: data.isCachedLocally.present
          ? data.isCachedLocally.value
          : this.isCachedLocally,
      syncedToPrimary: data.syncedToPrimary.present
          ? data.syncedToPrimary.value
          : this.syncedToPrimary,
      lastAccessedAt: data.lastAccessedAt.present
          ? data.lastAccessedAt.value
          : this.lastAccessedAt,
      ocrStatus: data.ocrStatus.present ? data.ocrStatus.value : this.ocrStatus,
      ocrQualityScore: data.ocrQualityScore.present
          ? data.ocrQualityScore.value
          : this.ocrQualityScore,
      ocrTextGz: data.ocrTextGz.present ? data.ocrTextGz.value : this.ocrTextGz,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Attachment(')
          ..write('id: $id, ')
          ..write('documentId: $documentId, ')
          ..write('actionItemId: $actionItemId, ')
          ..write('role: $role, ')
          ..write('parentAttachmentId: $parentAttachmentId, ')
          ..write('originalFilename: $originalFilename, ')
          ..write('mimeType: $mimeType, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('pageCount: $pageCount, ')
          ..write('blobUuid: $blobUuid, ')
          ..write('thumbBlobUuid: $thumbBlobUuid, ')
          ..write('thumbNonceB64: $thumbNonceB64, ')
          ..write('nonceB64: $nonceB64, ')
          ..write('sha256Hash: $sha256Hash, ')
          ..write('localState: $localState, ')
          ..write('isCachedLocally: $isCachedLocally, ')
          ..write('syncedToPrimary: $syncedToPrimary, ')
          ..write('lastAccessedAt: $lastAccessedAt, ')
          ..write('ocrStatus: $ocrStatus, ')
          ..write('ocrQualityScore: $ocrQualityScore, ')
          ..write('ocrTextGz: $ocrTextGz, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    documentId,
    actionItemId,
    role,
    parentAttachmentId,
    originalFilename,
    mimeType,
    sizeBytes,
    pageCount,
    blobUuid,
    thumbBlobUuid,
    thumbNonceB64,
    nonceB64,
    sha256Hash,
    localState,
    isCachedLocally,
    syncedToPrimary,
    lastAccessedAt,
    ocrStatus,
    ocrQualityScore,
    $driftBlobEquality.hash(ocrTextGz),
    sortOrder,
    isDeleted,
    deletedAt,
    hlcUpdatedAt,
    originDeviceId,
    createdAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Attachment &&
          other.id == this.id &&
          other.documentId == this.documentId &&
          other.actionItemId == this.actionItemId &&
          other.role == this.role &&
          other.parentAttachmentId == this.parentAttachmentId &&
          other.originalFilename == this.originalFilename &&
          other.mimeType == this.mimeType &&
          other.sizeBytes == this.sizeBytes &&
          other.pageCount == this.pageCount &&
          other.blobUuid == this.blobUuid &&
          other.thumbBlobUuid == this.thumbBlobUuid &&
          other.thumbNonceB64 == this.thumbNonceB64 &&
          other.nonceB64 == this.nonceB64 &&
          other.sha256Hash == this.sha256Hash &&
          other.localState == this.localState &&
          other.isCachedLocally == this.isCachedLocally &&
          other.syncedToPrimary == this.syncedToPrimary &&
          other.lastAccessedAt == this.lastAccessedAt &&
          other.ocrStatus == this.ocrStatus &&
          other.ocrQualityScore == this.ocrQualityScore &&
          $driftBlobEquality.equals(other.ocrTextGz, this.ocrTextGz) &&
          other.sortOrder == this.sortOrder &&
          other.isDeleted == this.isDeleted &&
          other.deletedAt == this.deletedAt &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.createdAt == this.createdAt);
}

class AttachmentsCompanion extends UpdateCompanion<Attachment> {
  final Value<String> id;
  final Value<String> documentId;
  final Value<String?> actionItemId;
  final Value<String> role;
  final Value<String?> parentAttachmentId;
  final Value<String> originalFilename;
  final Value<String> mimeType;
  final Value<int> sizeBytes;
  final Value<int> pageCount;
  final Value<String> blobUuid;
  final Value<String?> thumbBlobUuid;
  final Value<String?> thumbNonceB64;
  final Value<String> nonceB64;
  final Value<String> sha256Hash;
  final Value<String> localState;
  final Value<int> isCachedLocally;
  final Value<int> syncedToPrimary;
  final Value<int?> lastAccessedAt;
  final Value<String> ocrStatus;
  final Value<int?> ocrQualityScore;
  final Value<Uint8List?> ocrTextGz;
  final Value<int> sortOrder;
  final Value<int> isDeleted;
  final Value<int?> deletedAt;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> createdAt;
  final Value<int> rowid;
  const AttachmentsCompanion({
    this.id = const Value.absent(),
    this.documentId = const Value.absent(),
    this.actionItemId = const Value.absent(),
    this.role = const Value.absent(),
    this.parentAttachmentId = const Value.absent(),
    this.originalFilename = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.pageCount = const Value.absent(),
    this.blobUuid = const Value.absent(),
    this.thumbBlobUuid = const Value.absent(),
    this.thumbNonceB64 = const Value.absent(),
    this.nonceB64 = const Value.absent(),
    this.sha256Hash = const Value.absent(),
    this.localState = const Value.absent(),
    this.isCachedLocally = const Value.absent(),
    this.syncedToPrimary = const Value.absent(),
    this.lastAccessedAt = const Value.absent(),
    this.ocrStatus = const Value.absent(),
    this.ocrQualityScore = const Value.absent(),
    this.ocrTextGz = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AttachmentsCompanion.insert({
    required String id,
    required String documentId,
    this.actionItemId = const Value.absent(),
    this.role = const Value.absent(),
    this.parentAttachmentId = const Value.absent(),
    required String originalFilename,
    required String mimeType,
    required int sizeBytes,
    this.pageCount = const Value.absent(),
    required String blobUuid,
    this.thumbBlobUuid = const Value.absent(),
    this.thumbNonceB64 = const Value.absent(),
    required String nonceB64,
    required String sha256Hash,
    this.localState = const Value.absent(),
    this.isCachedLocally = const Value.absent(),
    this.syncedToPrimary = const Value.absent(),
    this.lastAccessedAt = const Value.absent(),
    this.ocrStatus = const Value.absent(),
    this.ocrQualityScore = const Value.absent(),
    this.ocrTextGz = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.deletedAt = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       documentId = Value(documentId),
       originalFilename = Value(originalFilename),
       mimeType = Value(mimeType),
       sizeBytes = Value(sizeBytes),
       blobUuid = Value(blobUuid),
       nonceB64 = Value(nonceB64),
       sha256Hash = Value(sha256Hash),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       createdAt = Value(createdAt);
  static Insertable<Attachment> custom({
    Expression<String>? id,
    Expression<String>? documentId,
    Expression<String>? actionItemId,
    Expression<String>? role,
    Expression<String>? parentAttachmentId,
    Expression<String>? originalFilename,
    Expression<String>? mimeType,
    Expression<int>? sizeBytes,
    Expression<int>? pageCount,
    Expression<String>? blobUuid,
    Expression<String>? thumbBlobUuid,
    Expression<String>? thumbNonceB64,
    Expression<String>? nonceB64,
    Expression<String>? sha256Hash,
    Expression<String>? localState,
    Expression<int>? isCachedLocally,
    Expression<int>? syncedToPrimary,
    Expression<int>? lastAccessedAt,
    Expression<String>? ocrStatus,
    Expression<int>? ocrQualityScore,
    Expression<Uint8List>? ocrTextGz,
    Expression<int>? sortOrder,
    Expression<int>? isDeleted,
    Expression<int>? deletedAt,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (documentId != null) 'document_id': documentId,
      if (actionItemId != null) 'action_item_id': actionItemId,
      if (role != null) 'role': role,
      if (parentAttachmentId != null)
        'parent_attachment_id': parentAttachmentId,
      if (originalFilename != null) 'original_filename': originalFilename,
      if (mimeType != null) 'mime_type': mimeType,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (pageCount != null) 'page_count': pageCount,
      if (blobUuid != null) 'blob_uuid': blobUuid,
      if (thumbBlobUuid != null) 'thumb_blob_uuid': thumbBlobUuid,
      if (thumbNonceB64 != null) 'thumb_nonce_b64': thumbNonceB64,
      if (nonceB64 != null) 'nonce_b64': nonceB64,
      if (sha256Hash != null) 'sha256_hash': sha256Hash,
      if (localState != null) 'local_state': localState,
      if (isCachedLocally != null) 'is_cached_locally': isCachedLocally,
      if (syncedToPrimary != null) 'synced_to_primary': syncedToPrimary,
      if (lastAccessedAt != null) 'last_accessed_at': lastAccessedAt,
      if (ocrStatus != null) 'ocr_status': ocrStatus,
      if (ocrQualityScore != null) 'ocr_quality_score': ocrQualityScore,
      if (ocrTextGz != null) 'ocr_text_gz': ocrTextGz,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AttachmentsCompanion copyWith({
    Value<String>? id,
    Value<String>? documentId,
    Value<String?>? actionItemId,
    Value<String>? role,
    Value<String?>? parentAttachmentId,
    Value<String>? originalFilename,
    Value<String>? mimeType,
    Value<int>? sizeBytes,
    Value<int>? pageCount,
    Value<String>? blobUuid,
    Value<String?>? thumbBlobUuid,
    Value<String?>? thumbNonceB64,
    Value<String>? nonceB64,
    Value<String>? sha256Hash,
    Value<String>? localState,
    Value<int>? isCachedLocally,
    Value<int>? syncedToPrimary,
    Value<int?>? lastAccessedAt,
    Value<String>? ocrStatus,
    Value<int?>? ocrQualityScore,
    Value<Uint8List?>? ocrTextGz,
    Value<int>? sortOrder,
    Value<int>? isDeleted,
    Value<int?>? deletedAt,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return AttachmentsCompanion(
      id: id ?? this.id,
      documentId: documentId ?? this.documentId,
      actionItemId: actionItemId ?? this.actionItemId,
      role: role ?? this.role,
      parentAttachmentId: parentAttachmentId ?? this.parentAttachmentId,
      originalFilename: originalFilename ?? this.originalFilename,
      mimeType: mimeType ?? this.mimeType,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      pageCount: pageCount ?? this.pageCount,
      blobUuid: blobUuid ?? this.blobUuid,
      thumbBlobUuid: thumbBlobUuid ?? this.thumbBlobUuid,
      thumbNonceB64: thumbNonceB64 ?? this.thumbNonceB64,
      nonceB64: nonceB64 ?? this.nonceB64,
      sha256Hash: sha256Hash ?? this.sha256Hash,
      localState: localState ?? this.localState,
      isCachedLocally: isCachedLocally ?? this.isCachedLocally,
      syncedToPrimary: syncedToPrimary ?? this.syncedToPrimary,
      lastAccessedAt: lastAccessedAt ?? this.lastAccessedAt,
      ocrStatus: ocrStatus ?? this.ocrStatus,
      ocrQualityScore: ocrQualityScore ?? this.ocrQualityScore,
      ocrTextGz: ocrTextGz ?? this.ocrTextGz,
      sortOrder: sortOrder ?? this.sortOrder,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAt: deletedAt ?? this.deletedAt,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (documentId.present) {
      map['document_id'] = Variable<String>(documentId.value);
    }
    if (actionItemId.present) {
      map['action_item_id'] = Variable<String>(actionItemId.value);
    }
    if (role.present) {
      map['role'] = Variable<String>(role.value);
    }
    if (parentAttachmentId.present) {
      map['parent_attachment_id'] = Variable<String>(parentAttachmentId.value);
    }
    if (originalFilename.present) {
      map['original_filename'] = Variable<String>(originalFilename.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (sizeBytes.present) {
      map['size_bytes'] = Variable<int>(sizeBytes.value);
    }
    if (pageCount.present) {
      map['page_count'] = Variable<int>(pageCount.value);
    }
    if (blobUuid.present) {
      map['blob_uuid'] = Variable<String>(blobUuid.value);
    }
    if (thumbBlobUuid.present) {
      map['thumb_blob_uuid'] = Variable<String>(thumbBlobUuid.value);
    }
    if (thumbNonceB64.present) {
      map['thumb_nonce_b64'] = Variable<String>(thumbNonceB64.value);
    }
    if (nonceB64.present) {
      map['nonce_b64'] = Variable<String>(nonceB64.value);
    }
    if (sha256Hash.present) {
      map['sha256_hash'] = Variable<String>(sha256Hash.value);
    }
    if (localState.present) {
      map['local_state'] = Variable<String>(localState.value);
    }
    if (isCachedLocally.present) {
      map['is_cached_locally'] = Variable<int>(isCachedLocally.value);
    }
    if (syncedToPrimary.present) {
      map['synced_to_primary'] = Variable<int>(syncedToPrimary.value);
    }
    if (lastAccessedAt.present) {
      map['last_accessed_at'] = Variable<int>(lastAccessedAt.value);
    }
    if (ocrStatus.present) {
      map['ocr_status'] = Variable<String>(ocrStatus.value);
    }
    if (ocrQualityScore.present) {
      map['ocr_quality_score'] = Variable<int>(ocrQualityScore.value);
    }
    if (ocrTextGz.present) {
      map['ocr_text_gz'] = Variable<Uint8List>(ocrTextGz.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AttachmentsCompanion(')
          ..write('id: $id, ')
          ..write('documentId: $documentId, ')
          ..write('actionItemId: $actionItemId, ')
          ..write('role: $role, ')
          ..write('parentAttachmentId: $parentAttachmentId, ')
          ..write('originalFilename: $originalFilename, ')
          ..write('mimeType: $mimeType, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('pageCount: $pageCount, ')
          ..write('blobUuid: $blobUuid, ')
          ..write('thumbBlobUuid: $thumbBlobUuid, ')
          ..write('thumbNonceB64: $thumbNonceB64, ')
          ..write('nonceB64: $nonceB64, ')
          ..write('sha256Hash: $sha256Hash, ')
          ..write('localState: $localState, ')
          ..write('isCachedLocally: $isCachedLocally, ')
          ..write('syncedToPrimary: $syncedToPrimary, ')
          ..write('lastAccessedAt: $lastAccessedAt, ')
          ..write('ocrStatus: $ocrStatus, ')
          ..write('ocrQualityScore: $ocrQualityScore, ')
          ..write('ocrTextGz: $ocrTextGz, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TagsTable extends Tags with TableInfo<$TagsTable, Tag> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TagsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _colorHexMeta = const VerificationMeta(
    'colorHex',
  );
  @override
  late final GeneratedColumn<String> colorHex = GeneratedColumn<String>(
    'color_hex',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    colorHex,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'tags';
  @override
  VerificationContext validateIntegrity(
    Insertable<Tag> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('color_hex')) {
      context.handle(
        _colorHexMeta,
        colorHex.isAcceptableOrUnknown(data['color_hex']!, _colorHexMeta),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Tag map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Tag(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      colorHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}color_hex'],
      ),
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
    );
  }

  @override
  $TagsTable createAlias(String alias) {
    return $TagsTable(attachedDatabase, alias);
  }
}

class Tag extends DataClass implements Insertable<Tag> {
  final String id;
  final String name;
  final String? colorHex;
  final int isDeleted;
  final String hlcUpdatedAt;
  final String originDeviceId;
  const Tag({
    required this.id,
    required this.name,
    this.colorHex,
    required this.isDeleted,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || colorHex != null) {
      map['color_hex'] = Variable<String>(colorHex);
    }
    map['is_deleted'] = Variable<int>(isDeleted);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    return map;
  }

  TagsCompanion toCompanion(bool nullToAbsent) {
    return TagsCompanion(
      id: Value(id),
      name: Value(name),
      colorHex: colorHex == null && nullToAbsent
          ? const Value.absent()
          : Value(colorHex),
      isDeleted: Value(isDeleted),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
    );
  }

  factory Tag.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Tag(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      colorHex: serializer.fromJson<String?>(json['colorHex']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'colorHex': serializer.toJson<String?>(colorHex),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
    };
  }

  Tag copyWith({
    String? id,
    String? name,
    Value<String?> colorHex = const Value.absent(),
    int? isDeleted,
    String? hlcUpdatedAt,
    String? originDeviceId,
  }) => Tag(
    id: id ?? this.id,
    name: name ?? this.name,
    colorHex: colorHex.present ? colorHex.value : this.colorHex,
    isDeleted: isDeleted ?? this.isDeleted,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
  );
  Tag copyWithCompanion(TagsCompanion data) {
    return Tag(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      colorHex: data.colorHex.present ? data.colorHex.value : this.colorHex,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Tag(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('colorHex: $colorHex, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, name, colorHex, isDeleted, hlcUpdatedAt, originDeviceId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Tag &&
          other.id == this.id &&
          other.name == this.name &&
          other.colorHex == this.colorHex &&
          other.isDeleted == this.isDeleted &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId);
}

class TagsCompanion extends UpdateCompanion<Tag> {
  final Value<String> id;
  final Value<String> name;
  final Value<String?> colorHex;
  final Value<int> isDeleted;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> rowid;
  const TagsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.colorHex = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TagsCompanion.insert({
    required String id,
    required String name,
    this.colorHex = const Value.absent(),
    this.isDeleted = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId);
  static Insertable<Tag> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? colorHex,
    Expression<int>? isDeleted,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (colorHex != null) 'color_hex': colorHex,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TagsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String?>? colorHex,
    Value<int>? isDeleted,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? rowid,
  }) {
    return TagsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      colorHex: colorHex ?? this.colorHex,
      isDeleted: isDeleted ?? this.isDeleted,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (colorHex.present) {
      map['color_hex'] = Variable<String>(colorHex.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TagsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('colorHex: $colorHex, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DocumentTagsTable extends DocumentTags
    with TableInfo<$DocumentTagsTable, DocumentTag> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DocumentTagsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _documentIdMeta = const VerificationMeta(
    'documentId',
  );
  @override
  late final GeneratedColumn<String> documentId = GeneratedColumn<String>(
    'document_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES documents (id)',
    ),
  );
  static const VerificationMeta _tagIdMeta = const VerificationMeta('tagId');
  @override
  late final GeneratedColumn<String> tagId = GeneratedColumn<String>(
    'tag_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES tags (id)',
    ),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    documentId,
    tagId,
    isDeleted,
    hlcUpdatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'document_tags';
  @override
  VerificationContext validateIntegrity(
    Insertable<DocumentTag> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('document_id')) {
      context.handle(
        _documentIdMeta,
        documentId.isAcceptableOrUnknown(data['document_id']!, _documentIdMeta),
      );
    } else if (isInserting) {
      context.missing(_documentIdMeta);
    }
    if (data.containsKey('tag_id')) {
      context.handle(
        _tagIdMeta,
        tagId.isAcceptableOrUnknown(data['tag_id']!, _tagIdMeta),
      );
    } else if (isInserting) {
      context.missing(_tagIdMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {documentId, tagId};
  @override
  DocumentTag map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DocumentTag(
      documentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}document_id'],
      )!,
      tagId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tag_id'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
    );
  }

  @override
  $DocumentTagsTable createAlias(String alias) {
    return $DocumentTagsTable(attachedDatabase, alias);
  }
}

class DocumentTag extends DataClass implements Insertable<DocumentTag> {
  final String documentId;
  final String tagId;
  final int isDeleted;
  final String hlcUpdatedAt;
  const DocumentTag({
    required this.documentId,
    required this.tagId,
    required this.isDeleted,
    required this.hlcUpdatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['document_id'] = Variable<String>(documentId);
    map['tag_id'] = Variable<String>(tagId);
    map['is_deleted'] = Variable<int>(isDeleted);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    return map;
  }

  DocumentTagsCompanion toCompanion(bool nullToAbsent) {
    return DocumentTagsCompanion(
      documentId: Value(documentId),
      tagId: Value(tagId),
      isDeleted: Value(isDeleted),
      hlcUpdatedAt: Value(hlcUpdatedAt),
    );
  }

  factory DocumentTag.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DocumentTag(
      documentId: serializer.fromJson<String>(json['documentId']),
      tagId: serializer.fromJson<String>(json['tagId']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'documentId': serializer.toJson<String>(documentId),
      'tagId': serializer.toJson<String>(tagId),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
    };
  }

  DocumentTag copyWith({
    String? documentId,
    String? tagId,
    int? isDeleted,
    String? hlcUpdatedAt,
  }) => DocumentTag(
    documentId: documentId ?? this.documentId,
    tagId: tagId ?? this.tagId,
    isDeleted: isDeleted ?? this.isDeleted,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
  );
  DocumentTag copyWithCompanion(DocumentTagsCompanion data) {
    return DocumentTag(
      documentId: data.documentId.present
          ? data.documentId.value
          : this.documentId,
      tagId: data.tagId.present ? data.tagId.value : this.tagId,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DocumentTag(')
          ..write('documentId: $documentId, ')
          ..write('tagId: $tagId, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(documentId, tagId, isDeleted, hlcUpdatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DocumentTag &&
          other.documentId == this.documentId &&
          other.tagId == this.tagId &&
          other.isDeleted == this.isDeleted &&
          other.hlcUpdatedAt == this.hlcUpdatedAt);
}

class DocumentTagsCompanion extends UpdateCompanion<DocumentTag> {
  final Value<String> documentId;
  final Value<String> tagId;
  final Value<int> isDeleted;
  final Value<String> hlcUpdatedAt;
  final Value<int> rowid;
  const DocumentTagsCompanion({
    this.documentId = const Value.absent(),
    this.tagId = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DocumentTagsCompanion.insert({
    required String documentId,
    required String tagId,
    this.isDeleted = const Value.absent(),
    required String hlcUpdatedAt,
    this.rowid = const Value.absent(),
  }) : documentId = Value(documentId),
       tagId = Value(tagId),
       hlcUpdatedAt = Value(hlcUpdatedAt);
  static Insertable<DocumentTag> custom({
    Expression<String>? documentId,
    Expression<String>? tagId,
    Expression<int>? isDeleted,
    Expression<String>? hlcUpdatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (documentId != null) 'document_id': documentId,
      if (tagId != null) 'tag_id': tagId,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DocumentTagsCompanion copyWith({
    Value<String>? documentId,
    Value<String>? tagId,
    Value<int>? isDeleted,
    Value<String>? hlcUpdatedAt,
    Value<int>? rowid,
  }) {
    return DocumentTagsCompanion(
      documentId: documentId ?? this.documentId,
      tagId: tagId ?? this.tagId,
      isDeleted: isDeleted ?? this.isDeleted,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (documentId.present) {
      map['document_id'] = Variable<String>(documentId.value);
    }
    if (tagId.present) {
      map['tag_id'] = Variable<String>(tagId.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DocumentTagsCompanion(')
          ..write('documentId: $documentId, ')
          ..write('tagId: $tagId, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DocumentLinksTable extends DocumentLinks
    with TableInfo<$DocumentLinksTable, DocumentLink> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DocumentLinksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceDocIdMeta = const VerificationMeta(
    'sourceDocId',
  );
  @override
  late final GeneratedColumn<String> sourceDocId = GeneratedColumn<String>(
    'source_doc_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES documents (id)',
    ),
  );
  static const VerificationMeta _targetDocIdMeta = const VerificationMeta(
    'targetDocId',
  );
  @override
  late final GeneratedColumn<String> targetDocId = GeneratedColumn<String>(
    'target_doc_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES documents (id)',
    ),
  );
  static const VerificationMeta _linkTypeMeta = const VerificationMeta(
    'linkType',
  );
  @override
  late final GeneratedColumn<String> linkType = GeneratedColumn<String>(
    'link_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    sourceDocId,
    targetDocId,
    linkType,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'document_links';
  @override
  VerificationContext validateIntegrity(
    Insertable<DocumentLink> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('source_doc_id')) {
      context.handle(
        _sourceDocIdMeta,
        sourceDocId.isAcceptableOrUnknown(
          data['source_doc_id']!,
          _sourceDocIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceDocIdMeta);
    }
    if (data.containsKey('target_doc_id')) {
      context.handle(
        _targetDocIdMeta,
        targetDocId.isAcceptableOrUnknown(
          data['target_doc_id']!,
          _targetDocIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_targetDocIdMeta);
    }
    if (data.containsKey('link_type')) {
      context.handle(
        _linkTypeMeta,
        linkType.isAcceptableOrUnknown(data['link_type']!, _linkTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_linkTypeMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DocumentLink map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DocumentLink(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sourceDocId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_doc_id'],
      )!,
      targetDocId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_doc_id'],
      )!,
      linkType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}link_type'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $DocumentLinksTable createAlias(String alias) {
    return $DocumentLinksTable(attachedDatabase, alias);
  }
}

class DocumentLink extends DataClass implements Insertable<DocumentLink> {
  final String id;
  final String sourceDocId;
  final String targetDocId;
  final String linkType;
  final int isDeleted;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final int createdAt;
  const DocumentLink({
    required this.id,
    required this.sourceDocId,
    required this.targetDocId,
    required this.linkType,
    required this.isDeleted,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['source_doc_id'] = Variable<String>(sourceDocId);
    map['target_doc_id'] = Variable<String>(targetDocId);
    map['link_type'] = Variable<String>(linkType);
    map['is_deleted'] = Variable<int>(isDeleted);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  DocumentLinksCompanion toCompanion(bool nullToAbsent) {
    return DocumentLinksCompanion(
      id: Value(id),
      sourceDocId: Value(sourceDocId),
      targetDocId: Value(targetDocId),
      linkType: Value(linkType),
      isDeleted: Value(isDeleted),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      createdAt: Value(createdAt),
    );
  }

  factory DocumentLink.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DocumentLink(
      id: serializer.fromJson<String>(json['id']),
      sourceDocId: serializer.fromJson<String>(json['sourceDocId']),
      targetDocId: serializer.fromJson<String>(json['targetDocId']),
      linkType: serializer.fromJson<String>(json['linkType']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'sourceDocId': serializer.toJson<String>(sourceDocId),
      'targetDocId': serializer.toJson<String>(targetDocId),
      'linkType': serializer.toJson<String>(linkType),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  DocumentLink copyWith({
    String? id,
    String? sourceDocId,
    String? targetDocId,
    String? linkType,
    int? isDeleted,
    String? hlcUpdatedAt,
    String? originDeviceId,
    int? createdAt,
  }) => DocumentLink(
    id: id ?? this.id,
    sourceDocId: sourceDocId ?? this.sourceDocId,
    targetDocId: targetDocId ?? this.targetDocId,
    linkType: linkType ?? this.linkType,
    isDeleted: isDeleted ?? this.isDeleted,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    createdAt: createdAt ?? this.createdAt,
  );
  DocumentLink copyWithCompanion(DocumentLinksCompanion data) {
    return DocumentLink(
      id: data.id.present ? data.id.value : this.id,
      sourceDocId: data.sourceDocId.present
          ? data.sourceDocId.value
          : this.sourceDocId,
      targetDocId: data.targetDocId.present
          ? data.targetDocId.value
          : this.targetDocId,
      linkType: data.linkType.present ? data.linkType.value : this.linkType,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DocumentLink(')
          ..write('id: $id, ')
          ..write('sourceDocId: $sourceDocId, ')
          ..write('targetDocId: $targetDocId, ')
          ..write('linkType: $linkType, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    sourceDocId,
    targetDocId,
    linkType,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DocumentLink &&
          other.id == this.id &&
          other.sourceDocId == this.sourceDocId &&
          other.targetDocId == this.targetDocId &&
          other.linkType == this.linkType &&
          other.isDeleted == this.isDeleted &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.createdAt == this.createdAt);
}

class DocumentLinksCompanion extends UpdateCompanion<DocumentLink> {
  final Value<String> id;
  final Value<String> sourceDocId;
  final Value<String> targetDocId;
  final Value<String> linkType;
  final Value<int> isDeleted;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> createdAt;
  final Value<int> rowid;
  const DocumentLinksCompanion({
    this.id = const Value.absent(),
    this.sourceDocId = const Value.absent(),
    this.targetDocId = const Value.absent(),
    this.linkType = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DocumentLinksCompanion.insert({
    required String id,
    required String sourceDocId,
    required String targetDocId,
    required String linkType,
    this.isDeleted = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sourceDocId = Value(sourceDocId),
       targetDocId = Value(targetDocId),
       linkType = Value(linkType),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       createdAt = Value(createdAt);
  static Insertable<DocumentLink> custom({
    Expression<String>? id,
    Expression<String>? sourceDocId,
    Expression<String>? targetDocId,
    Expression<String>? linkType,
    Expression<int>? isDeleted,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sourceDocId != null) 'source_doc_id': sourceDocId,
      if (targetDocId != null) 'target_doc_id': targetDocId,
      if (linkType != null) 'link_type': linkType,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DocumentLinksCompanion copyWith({
    Value<String>? id,
    Value<String>? sourceDocId,
    Value<String>? targetDocId,
    Value<String>? linkType,
    Value<int>? isDeleted,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return DocumentLinksCompanion(
      id: id ?? this.id,
      sourceDocId: sourceDocId ?? this.sourceDocId,
      targetDocId: targetDocId ?? this.targetDocId,
      linkType: linkType ?? this.linkType,
      isDeleted: isDeleted ?? this.isDeleted,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sourceDocId.present) {
      map['source_doc_id'] = Variable<String>(sourceDocId.value);
    }
    if (targetDocId.present) {
      map['target_doc_id'] = Variable<String>(targetDocId.value);
    }
    if (linkType.present) {
      map['link_type'] = Variable<String>(linkType.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DocumentLinksCompanion(')
          ..write('id: $id, ')
          ..write('sourceDocId: $sourceDocId, ')
          ..write('targetDocId: $targetDocId, ')
          ..write('linkType: $linkType, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DossiersTable extends Dossiers with TableInfo<$DossiersTable, Dossier> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DossiersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _workspaceIdMeta = const VerificationMeta(
    'workspaceId',
  );
  @override
  late final GeneratedColumn<String> workspaceId = GeneratedColumn<String>(
    'workspace_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES workspaces (id)',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _ownerFilterMeta = const VerificationMeta(
    'ownerFilter',
  );
  @override
  late final GeneratedColumn<String> ownerFilter = GeneratedColumn<String>(
    'owner_filter',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isPinnedMeta = const VerificationMeta(
    'isPinned',
  );
  @override
  late final GeneratedColumn<int> isPinned = GeneratedColumn<int>(
    'is_pinned',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fieldHlcsJsonMeta = const VerificationMeta(
    'fieldHlcsJson',
  );
  @override
  late final GeneratedColumn<String> fieldHlcsJson = GeneratedColumn<String>(
    'field_hlcs_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    workspaceId,
    name,
    description,
    ownerFilter,
    isPinned,
    isDeleted,
    deletedAt,
    hlcUpdatedAt,
    originDeviceId,
    fieldHlcsJson,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'dossiers';
  @override
  VerificationContext validateIntegrity(
    Insertable<Dossier> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('workspace_id')) {
      context.handle(
        _workspaceIdMeta,
        workspaceId.isAcceptableOrUnknown(
          data['workspace_id']!,
          _workspaceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_workspaceIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    }
    if (data.containsKey('owner_filter')) {
      context.handle(
        _ownerFilterMeta,
        ownerFilter.isAcceptableOrUnknown(
          data['owner_filter']!,
          _ownerFilterMeta,
        ),
      );
    }
    if (data.containsKey('is_pinned')) {
      context.handle(
        _isPinnedMeta,
        isPinned.isAcceptableOrUnknown(data['is_pinned']!, _isPinnedMeta),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('field_hlcs_json')) {
      context.handle(
        _fieldHlcsJsonMeta,
        fieldHlcsJson.isAcceptableOrUnknown(
          data['field_hlcs_json']!,
          _fieldHlcsJsonMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Dossier map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Dossier(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      workspaceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}workspace_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      ),
      ownerFilter: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_filter'],
      ),
      isPinned: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_pinned'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      fieldHlcsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}field_hlcs_json'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $DossiersTable createAlias(String alias) {
    return $DossiersTable(attachedDatabase, alias);
  }
}

class Dossier extends DataClass implements Insertable<Dossier> {
  final String id;
  final String workspaceId;
  final String name;
  final String? description;
  final String? ownerFilter;
  final int isPinned;
  final int isDeleted;
  final int? deletedAt;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final String fieldHlcsJson;
  final int updatedAt;
  const Dossier({
    required this.id,
    required this.workspaceId,
    required this.name,
    this.description,
    this.ownerFilter,
    required this.isPinned,
    required this.isDeleted,
    this.deletedAt,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.fieldHlcsJson,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['workspace_id'] = Variable<String>(workspaceId);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || description != null) {
      map['description'] = Variable<String>(description);
    }
    if (!nullToAbsent || ownerFilter != null) {
      map['owner_filter'] = Variable<String>(ownerFilter);
    }
    map['is_pinned'] = Variable<int>(isPinned);
    map['is_deleted'] = Variable<int>(isDeleted);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['field_hlcs_json'] = Variable<String>(fieldHlcsJson);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  DossiersCompanion toCompanion(bool nullToAbsent) {
    return DossiersCompanion(
      id: Value(id),
      workspaceId: Value(workspaceId),
      name: Value(name),
      description: description == null && nullToAbsent
          ? const Value.absent()
          : Value(description),
      ownerFilter: ownerFilter == null && nullToAbsent
          ? const Value.absent()
          : Value(ownerFilter),
      isPinned: Value(isPinned),
      isDeleted: Value(isDeleted),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      fieldHlcsJson: Value(fieldHlcsJson),
      updatedAt: Value(updatedAt),
    );
  }

  factory Dossier.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Dossier(
      id: serializer.fromJson<String>(json['id']),
      workspaceId: serializer.fromJson<String>(json['workspaceId']),
      name: serializer.fromJson<String>(json['name']),
      description: serializer.fromJson<String?>(json['description']),
      ownerFilter: serializer.fromJson<String?>(json['ownerFilter']),
      isPinned: serializer.fromJson<int>(json['isPinned']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      fieldHlcsJson: serializer.fromJson<String>(json['fieldHlcsJson']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'workspaceId': serializer.toJson<String>(workspaceId),
      'name': serializer.toJson<String>(name),
      'description': serializer.toJson<String?>(description),
      'ownerFilter': serializer.toJson<String?>(ownerFilter),
      'isPinned': serializer.toJson<int>(isPinned),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'fieldHlcsJson': serializer.toJson<String>(fieldHlcsJson),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Dossier copyWith({
    String? id,
    String? workspaceId,
    String? name,
    Value<String?> description = const Value.absent(),
    Value<String?> ownerFilter = const Value.absent(),
    int? isPinned,
    int? isDeleted,
    Value<int?> deletedAt = const Value.absent(),
    String? hlcUpdatedAt,
    String? originDeviceId,
    String? fieldHlcsJson,
    int? updatedAt,
  }) => Dossier(
    id: id ?? this.id,
    workspaceId: workspaceId ?? this.workspaceId,
    name: name ?? this.name,
    description: description.present ? description.value : this.description,
    ownerFilter: ownerFilter.present ? ownerFilter.value : this.ownerFilter,
    isPinned: isPinned ?? this.isPinned,
    isDeleted: isDeleted ?? this.isDeleted,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    fieldHlcsJson: fieldHlcsJson ?? this.fieldHlcsJson,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Dossier copyWithCompanion(DossiersCompanion data) {
    return Dossier(
      id: data.id.present ? data.id.value : this.id,
      workspaceId: data.workspaceId.present
          ? data.workspaceId.value
          : this.workspaceId,
      name: data.name.present ? data.name.value : this.name,
      description: data.description.present
          ? data.description.value
          : this.description,
      ownerFilter: data.ownerFilter.present
          ? data.ownerFilter.value
          : this.ownerFilter,
      isPinned: data.isPinned.present ? data.isPinned.value : this.isPinned,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      fieldHlcsJson: data.fieldHlcsJson.present
          ? data.fieldHlcsJson.value
          : this.fieldHlcsJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Dossier(')
          ..write('id: $id, ')
          ..write('workspaceId: $workspaceId, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('ownerFilter: $ownerFilter, ')
          ..write('isPinned: $isPinned, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('fieldHlcsJson: $fieldHlcsJson, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    workspaceId,
    name,
    description,
    ownerFilter,
    isPinned,
    isDeleted,
    deletedAt,
    hlcUpdatedAt,
    originDeviceId,
    fieldHlcsJson,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Dossier &&
          other.id == this.id &&
          other.workspaceId == this.workspaceId &&
          other.name == this.name &&
          other.description == this.description &&
          other.ownerFilter == this.ownerFilter &&
          other.isPinned == this.isPinned &&
          other.isDeleted == this.isDeleted &&
          other.deletedAt == this.deletedAt &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.fieldHlcsJson == this.fieldHlcsJson &&
          other.updatedAt == this.updatedAt);
}

class DossiersCompanion extends UpdateCompanion<Dossier> {
  final Value<String> id;
  final Value<String> workspaceId;
  final Value<String> name;
  final Value<String?> description;
  final Value<String?> ownerFilter;
  final Value<int> isPinned;
  final Value<int> isDeleted;
  final Value<int?> deletedAt;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<String> fieldHlcsJson;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const DossiersCompanion({
    this.id = const Value.absent(),
    this.workspaceId = const Value.absent(),
    this.name = const Value.absent(),
    this.description = const Value.absent(),
    this.ownerFilter = const Value.absent(),
    this.isPinned = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.fieldHlcsJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DossiersCompanion.insert({
    required String id,
    required String workspaceId,
    required String name,
    this.description = const Value.absent(),
    this.ownerFilter = const Value.absent(),
    this.isPinned = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.deletedAt = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    this.fieldHlcsJson = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       workspaceId = Value(workspaceId),
       name = Value(name),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       updatedAt = Value(updatedAt);
  static Insertable<Dossier> custom({
    Expression<String>? id,
    Expression<String>? workspaceId,
    Expression<String>? name,
    Expression<String>? description,
    Expression<String>? ownerFilter,
    Expression<int>? isPinned,
    Expression<int>? isDeleted,
    Expression<int>? deletedAt,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<String>? fieldHlcsJson,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (workspaceId != null) 'workspace_id': workspaceId,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (ownerFilter != null) 'owner_filter': ownerFilter,
      if (isPinned != null) 'is_pinned': isPinned,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (fieldHlcsJson != null) 'field_hlcs_json': fieldHlcsJson,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DossiersCompanion copyWith({
    Value<String>? id,
    Value<String>? workspaceId,
    Value<String>? name,
    Value<String?>? description,
    Value<String?>? ownerFilter,
    Value<int>? isPinned,
    Value<int>? isDeleted,
    Value<int?>? deletedAt,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<String>? fieldHlcsJson,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return DossiersCompanion(
      id: id ?? this.id,
      workspaceId: workspaceId ?? this.workspaceId,
      name: name ?? this.name,
      description: description ?? this.description,
      ownerFilter: ownerFilter ?? this.ownerFilter,
      isPinned: isPinned ?? this.isPinned,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAt: deletedAt ?? this.deletedAt,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      fieldHlcsJson: fieldHlcsJson ?? this.fieldHlcsJson,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (workspaceId.present) {
      map['workspace_id'] = Variable<String>(workspaceId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (ownerFilter.present) {
      map['owner_filter'] = Variable<String>(ownerFilter.value);
    }
    if (isPinned.present) {
      map['is_pinned'] = Variable<int>(isPinned.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (fieldHlcsJson.present) {
      map['field_hlcs_json'] = Variable<String>(fieldHlcsJson.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DossiersCompanion(')
          ..write('id: $id, ')
          ..write('workspaceId: $workspaceId, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('ownerFilter: $ownerFilter, ')
          ..write('isPinned: $isPinned, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('fieldHlcsJson: $fieldHlcsJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DossierRequirementsTable extends DossierRequirements
    with TableInfo<$DossierRequirementsTable, DossierRequirement> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DossierRequirementsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dossierIdMeta = const VerificationMeta(
    'dossierId',
  );
  @override
  late final GeneratedColumn<String> dossierId = GeneratedColumn<String>(
    'dossier_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES dossiers (id)',
    ),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _linkedDocumentIdMeta = const VerificationMeta(
    'linkedDocumentId',
  );
  @override
  late final GeneratedColumn<String> linkedDocumentId = GeneratedColumn<String>(
    'linked_document_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES documents (id)',
    ),
  );
  static const VerificationMeta _autoMatchRuleJsonMeta = const VerificationMeta(
    'autoMatchRuleJson',
  );
  @override
  late final GeneratedColumn<String> autoMatchRuleJson =
      GeneratedColumn<String>(
        'auto_match_rule_json',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _isMandatoryMeta = const VerificationMeta(
    'isMandatory',
  );
  @override
  late final GeneratedColumn<int> isMandatory = GeneratedColumn<int>(
    'is_mandatory',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    dossierId,
    title,
    linkedDocumentId,
    autoMatchRuleJson,
    isMandatory,
    sortOrder,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'dossier_requirements';
  @override
  VerificationContext validateIntegrity(
    Insertable<DossierRequirement> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('dossier_id')) {
      context.handle(
        _dossierIdMeta,
        dossierId.isAcceptableOrUnknown(data['dossier_id']!, _dossierIdMeta),
      );
    } else if (isInserting) {
      context.missing(_dossierIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('linked_document_id')) {
      context.handle(
        _linkedDocumentIdMeta,
        linkedDocumentId.isAcceptableOrUnknown(
          data['linked_document_id']!,
          _linkedDocumentIdMeta,
        ),
      );
    }
    if (data.containsKey('auto_match_rule_json')) {
      context.handle(
        _autoMatchRuleJsonMeta,
        autoMatchRuleJson.isAcceptableOrUnknown(
          data['auto_match_rule_json']!,
          _autoMatchRuleJsonMeta,
        ),
      );
    }
    if (data.containsKey('is_mandatory')) {
      context.handle(
        _isMandatoryMeta,
        isMandatory.isAcceptableOrUnknown(
          data['is_mandatory']!,
          _isMandatoryMeta,
        ),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DossierRequirement map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DossierRequirement(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      dossierId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}dossier_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      linkedDocumentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}linked_document_id'],
      ),
      autoMatchRuleJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}auto_match_rule_json'],
      ),
      isMandatory: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_mandatory'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $DossierRequirementsTable createAlias(String alias) {
    return $DossierRequirementsTable(attachedDatabase, alias);
  }
}

class DossierRequirement extends DataClass
    implements Insertable<DossierRequirement> {
  final String id;
  final String dossierId;
  final String title;
  final String? linkedDocumentId;
  final String? autoMatchRuleJson;
  final int isMandatory;
  final int sortOrder;
  final int isDeleted;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final int updatedAt;
  const DossierRequirement({
    required this.id,
    required this.dossierId,
    required this.title,
    this.linkedDocumentId,
    this.autoMatchRuleJson,
    required this.isMandatory,
    required this.sortOrder,
    required this.isDeleted,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['dossier_id'] = Variable<String>(dossierId);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || linkedDocumentId != null) {
      map['linked_document_id'] = Variable<String>(linkedDocumentId);
    }
    if (!nullToAbsent || autoMatchRuleJson != null) {
      map['auto_match_rule_json'] = Variable<String>(autoMatchRuleJson);
    }
    map['is_mandatory'] = Variable<int>(isMandatory);
    map['sort_order'] = Variable<int>(sortOrder);
    map['is_deleted'] = Variable<int>(isDeleted);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  DossierRequirementsCompanion toCompanion(bool nullToAbsent) {
    return DossierRequirementsCompanion(
      id: Value(id),
      dossierId: Value(dossierId),
      title: Value(title),
      linkedDocumentId: linkedDocumentId == null && nullToAbsent
          ? const Value.absent()
          : Value(linkedDocumentId),
      autoMatchRuleJson: autoMatchRuleJson == null && nullToAbsent
          ? const Value.absent()
          : Value(autoMatchRuleJson),
      isMandatory: Value(isMandatory),
      sortOrder: Value(sortOrder),
      isDeleted: Value(isDeleted),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      updatedAt: Value(updatedAt),
    );
  }

  factory DossierRequirement.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DossierRequirement(
      id: serializer.fromJson<String>(json['id']),
      dossierId: serializer.fromJson<String>(json['dossierId']),
      title: serializer.fromJson<String>(json['title']),
      linkedDocumentId: serializer.fromJson<String?>(json['linkedDocumentId']),
      autoMatchRuleJson: serializer.fromJson<String?>(
        json['autoMatchRuleJson'],
      ),
      isMandatory: serializer.fromJson<int>(json['isMandatory']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'dossierId': serializer.toJson<String>(dossierId),
      'title': serializer.toJson<String>(title),
      'linkedDocumentId': serializer.toJson<String?>(linkedDocumentId),
      'autoMatchRuleJson': serializer.toJson<String?>(autoMatchRuleJson),
      'isMandatory': serializer.toJson<int>(isMandatory),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  DossierRequirement copyWith({
    String? id,
    String? dossierId,
    String? title,
    Value<String?> linkedDocumentId = const Value.absent(),
    Value<String?> autoMatchRuleJson = const Value.absent(),
    int? isMandatory,
    int? sortOrder,
    int? isDeleted,
    String? hlcUpdatedAt,
    String? originDeviceId,
    int? updatedAt,
  }) => DossierRequirement(
    id: id ?? this.id,
    dossierId: dossierId ?? this.dossierId,
    title: title ?? this.title,
    linkedDocumentId: linkedDocumentId.present
        ? linkedDocumentId.value
        : this.linkedDocumentId,
    autoMatchRuleJson: autoMatchRuleJson.present
        ? autoMatchRuleJson.value
        : this.autoMatchRuleJson,
    isMandatory: isMandatory ?? this.isMandatory,
    sortOrder: sortOrder ?? this.sortOrder,
    isDeleted: isDeleted ?? this.isDeleted,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  DossierRequirement copyWithCompanion(DossierRequirementsCompanion data) {
    return DossierRequirement(
      id: data.id.present ? data.id.value : this.id,
      dossierId: data.dossierId.present ? data.dossierId.value : this.dossierId,
      title: data.title.present ? data.title.value : this.title,
      linkedDocumentId: data.linkedDocumentId.present
          ? data.linkedDocumentId.value
          : this.linkedDocumentId,
      autoMatchRuleJson: data.autoMatchRuleJson.present
          ? data.autoMatchRuleJson.value
          : this.autoMatchRuleJson,
      isMandatory: data.isMandatory.present
          ? data.isMandatory.value
          : this.isMandatory,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DossierRequirement(')
          ..write('id: $id, ')
          ..write('dossierId: $dossierId, ')
          ..write('title: $title, ')
          ..write('linkedDocumentId: $linkedDocumentId, ')
          ..write('autoMatchRuleJson: $autoMatchRuleJson, ')
          ..write('isMandatory: $isMandatory, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    dossierId,
    title,
    linkedDocumentId,
    autoMatchRuleJson,
    isMandatory,
    sortOrder,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DossierRequirement &&
          other.id == this.id &&
          other.dossierId == this.dossierId &&
          other.title == this.title &&
          other.linkedDocumentId == this.linkedDocumentId &&
          other.autoMatchRuleJson == this.autoMatchRuleJson &&
          other.isMandatory == this.isMandatory &&
          other.sortOrder == this.sortOrder &&
          other.isDeleted == this.isDeleted &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.updatedAt == this.updatedAt);
}

class DossierRequirementsCompanion extends UpdateCompanion<DossierRequirement> {
  final Value<String> id;
  final Value<String> dossierId;
  final Value<String> title;
  final Value<String?> linkedDocumentId;
  final Value<String?> autoMatchRuleJson;
  final Value<int> isMandatory;
  final Value<int> sortOrder;
  final Value<int> isDeleted;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const DossierRequirementsCompanion({
    this.id = const Value.absent(),
    this.dossierId = const Value.absent(),
    this.title = const Value.absent(),
    this.linkedDocumentId = const Value.absent(),
    this.autoMatchRuleJson = const Value.absent(),
    this.isMandatory = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DossierRequirementsCompanion.insert({
    required String id,
    required String dossierId,
    required String title,
    this.linkedDocumentId = const Value.absent(),
    this.autoMatchRuleJson = const Value.absent(),
    this.isMandatory = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       dossierId = Value(dossierId),
       title = Value(title),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       updatedAt = Value(updatedAt);
  static Insertable<DossierRequirement> custom({
    Expression<String>? id,
    Expression<String>? dossierId,
    Expression<String>? title,
    Expression<String>? linkedDocumentId,
    Expression<String>? autoMatchRuleJson,
    Expression<int>? isMandatory,
    Expression<int>? sortOrder,
    Expression<int>? isDeleted,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (dossierId != null) 'dossier_id': dossierId,
      if (title != null) 'title': title,
      if (linkedDocumentId != null) 'linked_document_id': linkedDocumentId,
      if (autoMatchRuleJson != null) 'auto_match_rule_json': autoMatchRuleJson,
      if (isMandatory != null) 'is_mandatory': isMandatory,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DossierRequirementsCompanion copyWith({
    Value<String>? id,
    Value<String>? dossierId,
    Value<String>? title,
    Value<String?>? linkedDocumentId,
    Value<String?>? autoMatchRuleJson,
    Value<int>? isMandatory,
    Value<int>? sortOrder,
    Value<int>? isDeleted,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return DossierRequirementsCompanion(
      id: id ?? this.id,
      dossierId: dossierId ?? this.dossierId,
      title: title ?? this.title,
      linkedDocumentId: linkedDocumentId ?? this.linkedDocumentId,
      autoMatchRuleJson: autoMatchRuleJson ?? this.autoMatchRuleJson,
      isMandatory: isMandatory ?? this.isMandatory,
      sortOrder: sortOrder ?? this.sortOrder,
      isDeleted: isDeleted ?? this.isDeleted,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (dossierId.present) {
      map['dossier_id'] = Variable<String>(dossierId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (linkedDocumentId.present) {
      map['linked_document_id'] = Variable<String>(linkedDocumentId.value);
    }
    if (autoMatchRuleJson.present) {
      map['auto_match_rule_json'] = Variable<String>(autoMatchRuleJson.value);
    }
    if (isMandatory.present) {
      map['is_mandatory'] = Variable<int>(isMandatory.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DossierRequirementsCompanion(')
          ..write('id: $id, ')
          ..write('dossierId: $dossierId, ')
          ..write('title: $title, ')
          ..write('linkedDocumentId: $linkedDocumentId, ')
          ..write('autoMatchRuleJson: $autoMatchRuleJson, ')
          ..write('isMandatory: $isMandatory, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AuditEntriesTable extends AuditEntries
    with TableInfo<$AuditEntriesTable, AuditEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AuditEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _documentIdMeta = const VerificationMeta(
    'documentId',
  );
  @override
  late final GeneratedColumn<String> documentId = GeneratedColumn<String>(
    'document_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES documents (id)',
    ),
  );
  static const VerificationMeta _actionItemIdMeta = const VerificationMeta(
    'actionItemId',
  );
  @override
  late final GeneratedColumn<String> actionItemId = GeneratedColumn<String>(
    'action_item_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _eventTypeMeta = const VerificationMeta(
    'eventType',
  );
  @override
  late final GeneratedColumn<String> eventType = GeneratedColumn<String>(
    'event_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    documentId,
    actionItemId,
    eventType,
    payloadJson,
    hlcUpdatedAt,
    originDeviceId,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'audit_log';
  @override
  VerificationContext validateIntegrity(
    Insertable<AuditEntry> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('document_id')) {
      context.handle(
        _documentIdMeta,
        documentId.isAcceptableOrUnknown(data['document_id']!, _documentIdMeta),
      );
    } else if (isInserting) {
      context.missing(_documentIdMeta);
    }
    if (data.containsKey('action_item_id')) {
      context.handle(
        _actionItemIdMeta,
        actionItemId.isAcceptableOrUnknown(
          data['action_item_id']!,
          _actionItemIdMeta,
        ),
      );
    }
    if (data.containsKey('event_type')) {
      context.handle(
        _eventTypeMeta,
        eventType.isAcceptableOrUnknown(data['event_type']!, _eventTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_eventTypeMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AuditEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AuditEntry(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      documentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}document_id'],
      )!,
      actionItemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}action_item_id'],
      ),
      eventType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_type'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $AuditEntriesTable createAlias(String alias) {
    return $AuditEntriesTable(attachedDatabase, alias);
  }
}

class AuditEntry extends DataClass implements Insertable<AuditEntry> {
  final String id;
  final String documentId;
  final String? actionItemId;
  final String eventType;
  final String payloadJson;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final int createdAt;
  const AuditEntry({
    required this.id,
    required this.documentId,
    this.actionItemId,
    required this.eventType,
    required this.payloadJson,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['document_id'] = Variable<String>(documentId);
    if (!nullToAbsent || actionItemId != null) {
      map['action_item_id'] = Variable<String>(actionItemId);
    }
    map['event_type'] = Variable<String>(eventType);
    map['payload_json'] = Variable<String>(payloadJson);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  AuditEntriesCompanion toCompanion(bool nullToAbsent) {
    return AuditEntriesCompanion(
      id: Value(id),
      documentId: Value(documentId),
      actionItemId: actionItemId == null && nullToAbsent
          ? const Value.absent()
          : Value(actionItemId),
      eventType: Value(eventType),
      payloadJson: Value(payloadJson),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      createdAt: Value(createdAt),
    );
  }

  factory AuditEntry.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AuditEntry(
      id: serializer.fromJson<String>(json['id']),
      documentId: serializer.fromJson<String>(json['documentId']),
      actionItemId: serializer.fromJson<String?>(json['actionItemId']),
      eventType: serializer.fromJson<String>(json['eventType']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'documentId': serializer.toJson<String>(documentId),
      'actionItemId': serializer.toJson<String?>(actionItemId),
      'eventType': serializer.toJson<String>(eventType),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  AuditEntry copyWith({
    String? id,
    String? documentId,
    Value<String?> actionItemId = const Value.absent(),
    String? eventType,
    String? payloadJson,
    String? hlcUpdatedAt,
    String? originDeviceId,
    int? createdAt,
  }) => AuditEntry(
    id: id ?? this.id,
    documentId: documentId ?? this.documentId,
    actionItemId: actionItemId.present ? actionItemId.value : this.actionItemId,
    eventType: eventType ?? this.eventType,
    payloadJson: payloadJson ?? this.payloadJson,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    createdAt: createdAt ?? this.createdAt,
  );
  AuditEntry copyWithCompanion(AuditEntriesCompanion data) {
    return AuditEntry(
      id: data.id.present ? data.id.value : this.id,
      documentId: data.documentId.present
          ? data.documentId.value
          : this.documentId,
      actionItemId: data.actionItemId.present
          ? data.actionItemId.value
          : this.actionItemId,
      eventType: data.eventType.present ? data.eventType.value : this.eventType,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AuditEntry(')
          ..write('id: $id, ')
          ..write('documentId: $documentId, ')
          ..write('actionItemId: $actionItemId, ')
          ..write('eventType: $eventType, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    documentId,
    actionItemId,
    eventType,
    payloadJson,
    hlcUpdatedAt,
    originDeviceId,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AuditEntry &&
          other.id == this.id &&
          other.documentId == this.documentId &&
          other.actionItemId == this.actionItemId &&
          other.eventType == this.eventType &&
          other.payloadJson == this.payloadJson &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.createdAt == this.createdAt);
}

class AuditEntriesCompanion extends UpdateCompanion<AuditEntry> {
  final Value<String> id;
  final Value<String> documentId;
  final Value<String?> actionItemId;
  final Value<String> eventType;
  final Value<String> payloadJson;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> createdAt;
  final Value<int> rowid;
  const AuditEntriesCompanion({
    this.id = const Value.absent(),
    this.documentId = const Value.absent(),
    this.actionItemId = const Value.absent(),
    this.eventType = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AuditEntriesCompanion.insert({
    required String id,
    required String documentId,
    this.actionItemId = const Value.absent(),
    required String eventType,
    this.payloadJson = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       documentId = Value(documentId),
       eventType = Value(eventType),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       createdAt = Value(createdAt);
  static Insertable<AuditEntry> custom({
    Expression<String>? id,
    Expression<String>? documentId,
    Expression<String>? actionItemId,
    Expression<String>? eventType,
    Expression<String>? payloadJson,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (documentId != null) 'document_id': documentId,
      if (actionItemId != null) 'action_item_id': actionItemId,
      if (eventType != null) 'event_type': eventType,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AuditEntriesCompanion copyWith({
    Value<String>? id,
    Value<String>? documentId,
    Value<String?>? actionItemId,
    Value<String>? eventType,
    Value<String>? payloadJson,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return AuditEntriesCompanion(
      id: id ?? this.id,
      documentId: documentId ?? this.documentId,
      actionItemId: actionItemId ?? this.actionItemId,
      eventType: eventType ?? this.eventType,
      payloadJson: payloadJson ?? this.payloadJson,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (documentId.present) {
      map['document_id'] = Variable<String>(documentId.value);
    }
    if (actionItemId.present) {
      map['action_item_id'] = Variable<String>(actionItemId.value);
    }
    if (eventType.present) {
      map['event_type'] = Variable<String>(eventType.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AuditEntriesCompanion(')
          ..write('id: $id, ')
          ..write('documentId: $documentId, ')
          ..write('actionItemId: $actionItemId, ')
          ..write('eventType: $eventType, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SavedPresetsTable extends SavedPresets
    with TableInfo<$SavedPresetsTable, SavedPreset> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SavedPresetsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _presetTypeMeta = const VerificationMeta(
    'presetType',
  );
  @override
  late final GeneratedColumn<String> presetType = GeneratedColumn<String>(
    'preset_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _configJsonMeta = const VerificationMeta(
    'configJson',
  );
  @override
  late final GeneratedColumn<String> configJson = GeneratedColumn<String>(
    'config_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    presetType,
    name,
    configJson,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'saved_presets';
  @override
  VerificationContext validateIntegrity(
    Insertable<SavedPreset> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('preset_type')) {
      context.handle(
        _presetTypeMeta,
        presetType.isAcceptableOrUnknown(data['preset_type']!, _presetTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_presetTypeMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('config_json')) {
      context.handle(
        _configJsonMeta,
        configJson.isAcceptableOrUnknown(data['config_json']!, _configJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_configJsonMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SavedPreset map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SavedPreset(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      presetType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}preset_type'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      configJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}config_json'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SavedPresetsTable createAlias(String alias) {
    return $SavedPresetsTable(attachedDatabase, alias);
  }
}

class SavedPreset extends DataClass implements Insertable<SavedPreset> {
  final String id;
  final String presetType;
  final String name;
  final String configJson;
  final int isDeleted;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final int updatedAt;
  const SavedPreset({
    required this.id,
    required this.presetType,
    required this.name,
    required this.configJson,
    required this.isDeleted,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['preset_type'] = Variable<String>(presetType);
    map['name'] = Variable<String>(name);
    map['config_json'] = Variable<String>(configJson);
    map['is_deleted'] = Variable<int>(isDeleted);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SavedPresetsCompanion toCompanion(bool nullToAbsent) {
    return SavedPresetsCompanion(
      id: Value(id),
      presetType: Value(presetType),
      name: Value(name),
      configJson: Value(configJson),
      isDeleted: Value(isDeleted),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      updatedAt: Value(updatedAt),
    );
  }

  factory SavedPreset.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SavedPreset(
      id: serializer.fromJson<String>(json['id']),
      presetType: serializer.fromJson<String>(json['presetType']),
      name: serializer.fromJson<String>(json['name']),
      configJson: serializer.fromJson<String>(json['configJson']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'presetType': serializer.toJson<String>(presetType),
      'name': serializer.toJson<String>(name),
      'configJson': serializer.toJson<String>(configJson),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  SavedPreset copyWith({
    String? id,
    String? presetType,
    String? name,
    String? configJson,
    int? isDeleted,
    String? hlcUpdatedAt,
    String? originDeviceId,
    int? updatedAt,
  }) => SavedPreset(
    id: id ?? this.id,
    presetType: presetType ?? this.presetType,
    name: name ?? this.name,
    configJson: configJson ?? this.configJson,
    isDeleted: isDeleted ?? this.isDeleted,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  SavedPreset copyWithCompanion(SavedPresetsCompanion data) {
    return SavedPreset(
      id: data.id.present ? data.id.value : this.id,
      presetType: data.presetType.present
          ? data.presetType.value
          : this.presetType,
      name: data.name.present ? data.name.value : this.name,
      configJson: data.configJson.present
          ? data.configJson.value
          : this.configJson,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SavedPreset(')
          ..write('id: $id, ')
          ..write('presetType: $presetType, ')
          ..write('name: $name, ')
          ..write('configJson: $configJson, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    presetType,
    name,
    configJson,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SavedPreset &&
          other.id == this.id &&
          other.presetType == this.presetType &&
          other.name == this.name &&
          other.configJson == this.configJson &&
          other.isDeleted == this.isDeleted &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.updatedAt == this.updatedAt);
}

class SavedPresetsCompanion extends UpdateCompanion<SavedPreset> {
  final Value<String> id;
  final Value<String> presetType;
  final Value<String> name;
  final Value<String> configJson;
  final Value<int> isDeleted;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SavedPresetsCompanion({
    this.id = const Value.absent(),
    this.presetType = const Value.absent(),
    this.name = const Value.absent(),
    this.configJson = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SavedPresetsCompanion.insert({
    required String id,
    required String presetType,
    required String name,
    required String configJson,
    this.isDeleted = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       presetType = Value(presetType),
       name = Value(name),
       configJson = Value(configJson),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       updatedAt = Value(updatedAt);
  static Insertable<SavedPreset> custom({
    Expression<String>? id,
    Expression<String>? presetType,
    Expression<String>? name,
    Expression<String>? configJson,
    Expression<int>? isDeleted,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (presetType != null) 'preset_type': presetType,
      if (name != null) 'name': name,
      if (configJson != null) 'config_json': configJson,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SavedPresetsCompanion copyWith({
    Value<String>? id,
    Value<String>? presetType,
    Value<String>? name,
    Value<String>? configJson,
    Value<int>? isDeleted,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return SavedPresetsCompanion(
      id: id ?? this.id,
      presetType: presetType ?? this.presetType,
      name: name ?? this.name,
      configJson: configJson ?? this.configJson,
      isDeleted: isDeleted ?? this.isDeleted,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (presetType.present) {
      map['preset_type'] = Variable<String>(presetType.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (configJson.present) {
      map['config_json'] = Variable<String>(configJson.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SavedPresetsCompanion(')
          ..write('id: $id, ')
          ..write('presetType: $presetType, ')
          ..write('name: $name, ')
          ..write('configJson: $configJson, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PairedDevicesTable extends PairedDevices
    with TableInfo<$PairedDevicesTable, PairedDevice> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PairedDevicesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceNameMeta = const VerificationMeta(
    'deviceName',
  );
  @override
  late final GeneratedColumn<String> deviceName = GeneratedColumn<String>(
    'device_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _platformMeta = const VerificationMeta(
    'platform',
  );
  @override
  late final GeneratedColumn<String> platform = GeneratedColumn<String>(
    'platform',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _certFingerprintSha256Meta =
      const VerificationMeta('certFingerprintSha256');
  @override
  late final GeneratedColumn<String> certFingerprintSha256 =
      GeneratedColumn<String>(
        'cert_fingerprint_sha256',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _lastKnownIpMeta = const VerificationMeta(
    'lastKnownIp',
  );
  @override
  late final GeneratedColumn<String> lastKnownIp = GeneratedColumn<String>(
    'last_known_ip',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastKnownPortMeta = const VerificationMeta(
    'lastKnownPort',
  );
  @override
  late final GeneratedColumn<int> lastKnownPort = GeneratedColumn<int>(
    'last_known_port',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _macAddressMeta = const VerificationMeta(
    'macAddress',
  );
  @override
  late final GeneratedColumn<String> macAddress = GeneratedColumn<String>(
    'mac_address',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastPulledHlcMeta = const VerificationMeta(
    'lastPulledHlc',
  );
  @override
  late final GeneratedColumn<String> lastPulledHlc = GeneratedColumn<String>(
    'last_pulled_hlc',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastPushedHlcMeta = const VerificationMeta(
    'lastPushedHlc',
  );
  @override
  late final GeneratedColumn<String> lastPushedHlc = GeneratedColumn<String>(
    'last_pushed_hlc',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastSyncAtMeta = const VerificationMeta(
    'lastSyncAt',
  );
  @override
  late final GeneratedColumn<int> lastSyncAt = GeneratedColumn<int>(
    'last_sync_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isRevokedMeta = const VerificationMeta(
    'isRevoked',
  );
  @override
  late final GeneratedColumn<int> isRevoked = GeneratedColumn<int>(
    'is_revoked',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _deviceRoleMeta = const VerificationMeta(
    'deviceRole',
  );
  @override
  late final GeneratedColumn<String> deviceRole = GeneratedColumn<String>(
    'device_role',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('primary_vault'),
  );
  static const VerificationMeta _vpnHostMeta = const VerificationMeta(
    'vpnHost',
  );
  @override
  late final GeneratedColumn<String> vpnHost = GeneratedColumn<String>(
    'vpn_host',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _vpnPortMeta = const VerificationMeta(
    'vpnPort',
  );
  @override
  late final GeneratedColumn<int> vpnPort = GeneratedColumn<int>(
    'vpn_port',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(47821),
  );
  static const VerificationMeta _fallbackMirrorEnabledMeta =
      const VerificationMeta('fallbackMirrorEnabled');
  @override
  late final GeneratedColumn<int> fallbackMirrorEnabled = GeneratedColumn<int>(
    'fallback_mirror_enabled',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    deviceId,
    deviceName,
    platform,
    certFingerprintSha256,
    lastKnownIp,
    lastKnownPort,
    macAddress,
    lastPulledHlc,
    lastPushedHlc,
    lastSyncAt,
    isRevoked,
    deviceRole,
    vpnHost,
    vpnPort,
    fallbackMirrorEnabled,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'paired_devices';
  @override
  VerificationContext validateIntegrity(
    Insertable<PairedDevice> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('device_name')) {
      context.handle(
        _deviceNameMeta,
        deviceName.isAcceptableOrUnknown(data['device_name']!, _deviceNameMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceNameMeta);
    }
    if (data.containsKey('platform')) {
      context.handle(
        _platformMeta,
        platform.isAcceptableOrUnknown(data['platform']!, _platformMeta),
      );
    } else if (isInserting) {
      context.missing(_platformMeta);
    }
    if (data.containsKey('cert_fingerprint_sha256')) {
      context.handle(
        _certFingerprintSha256Meta,
        certFingerprintSha256.isAcceptableOrUnknown(
          data['cert_fingerprint_sha256']!,
          _certFingerprintSha256Meta,
        ),
      );
    } else if (isInserting) {
      context.missing(_certFingerprintSha256Meta);
    }
    if (data.containsKey('last_known_ip')) {
      context.handle(
        _lastKnownIpMeta,
        lastKnownIp.isAcceptableOrUnknown(
          data['last_known_ip']!,
          _lastKnownIpMeta,
        ),
      );
    }
    if (data.containsKey('last_known_port')) {
      context.handle(
        _lastKnownPortMeta,
        lastKnownPort.isAcceptableOrUnknown(
          data['last_known_port']!,
          _lastKnownPortMeta,
        ),
      );
    }
    if (data.containsKey('mac_address')) {
      context.handle(
        _macAddressMeta,
        macAddress.isAcceptableOrUnknown(data['mac_address']!, _macAddressMeta),
      );
    }
    if (data.containsKey('last_pulled_hlc')) {
      context.handle(
        _lastPulledHlcMeta,
        lastPulledHlc.isAcceptableOrUnknown(
          data['last_pulled_hlc']!,
          _lastPulledHlcMeta,
        ),
      );
    }
    if (data.containsKey('last_pushed_hlc')) {
      context.handle(
        _lastPushedHlcMeta,
        lastPushedHlc.isAcceptableOrUnknown(
          data['last_pushed_hlc']!,
          _lastPushedHlcMeta,
        ),
      );
    }
    if (data.containsKey('last_sync_at')) {
      context.handle(
        _lastSyncAtMeta,
        lastSyncAt.isAcceptableOrUnknown(
          data['last_sync_at']!,
          _lastSyncAtMeta,
        ),
      );
    }
    if (data.containsKey('is_revoked')) {
      context.handle(
        _isRevokedMeta,
        isRevoked.isAcceptableOrUnknown(data['is_revoked']!, _isRevokedMeta),
      );
    }
    if (data.containsKey('device_role')) {
      context.handle(
        _deviceRoleMeta,
        deviceRole.isAcceptableOrUnknown(data['device_role']!, _deviceRoleMeta),
      );
    }
    if (data.containsKey('vpn_host')) {
      context.handle(
        _vpnHostMeta,
        vpnHost.isAcceptableOrUnknown(data['vpn_host']!, _vpnHostMeta),
      );
    }
    if (data.containsKey('vpn_port')) {
      context.handle(
        _vpnPortMeta,
        vpnPort.isAcceptableOrUnknown(data['vpn_port']!, _vpnPortMeta),
      );
    }
    if (data.containsKey('fallback_mirror_enabled')) {
      context.handle(
        _fallbackMirrorEnabledMeta,
        fallbackMirrorEnabled.isAcceptableOrUnknown(
          data['fallback_mirror_enabled']!,
          _fallbackMirrorEnabledMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {deviceId};
  @override
  PairedDevice map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PairedDevice(
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      deviceName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_name'],
      )!,
      platform: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}platform'],
      )!,
      certFingerprintSha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cert_fingerprint_sha256'],
      )!,
      lastKnownIp: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_known_ip'],
      ),
      lastKnownPort: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_known_port'],
      ),
      macAddress: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mac_address'],
      ),
      lastPulledHlc: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_pulled_hlc'],
      ),
      lastPushedHlc: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_pushed_hlc'],
      ),
      lastSyncAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_sync_at'],
      ),
      isRevoked: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_revoked'],
      )!,
      deviceRole: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_role'],
      )!,
      vpnHost: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}vpn_host'],
      ),
      vpnPort: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}vpn_port'],
      )!,
      fallbackMirrorEnabled: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}fallback_mirror_enabled'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $PairedDevicesTable createAlias(String alias) {
    return $PairedDevicesTable(attachedDatabase, alias);
  }
}

class PairedDevice extends DataClass implements Insertable<PairedDevice> {
  final String deviceId;
  final String deviceName;
  final String platform;
  final String certFingerprintSha256;
  final String? lastKnownIp;
  final int? lastKnownPort;
  final String? macAddress;
  final String? lastPulledHlc;
  final String? lastPushedHlc;
  final int? lastSyncAt;
  final int isRevoked;
  final String deviceRole;
  final String? vpnHost;
  final int vpnPort;
  final int fallbackMirrorEnabled;
  final int createdAt;
  const PairedDevice({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.certFingerprintSha256,
    this.lastKnownIp,
    this.lastKnownPort,
    this.macAddress,
    this.lastPulledHlc,
    this.lastPushedHlc,
    this.lastSyncAt,
    required this.isRevoked,
    required this.deviceRole,
    this.vpnHost,
    required this.vpnPort,
    required this.fallbackMirrorEnabled,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['device_id'] = Variable<String>(deviceId);
    map['device_name'] = Variable<String>(deviceName);
    map['platform'] = Variable<String>(platform);
    map['cert_fingerprint_sha256'] = Variable<String>(certFingerprintSha256);
    if (!nullToAbsent || lastKnownIp != null) {
      map['last_known_ip'] = Variable<String>(lastKnownIp);
    }
    if (!nullToAbsent || lastKnownPort != null) {
      map['last_known_port'] = Variable<int>(lastKnownPort);
    }
    if (!nullToAbsent || macAddress != null) {
      map['mac_address'] = Variable<String>(macAddress);
    }
    if (!nullToAbsent || lastPulledHlc != null) {
      map['last_pulled_hlc'] = Variable<String>(lastPulledHlc);
    }
    if (!nullToAbsent || lastPushedHlc != null) {
      map['last_pushed_hlc'] = Variable<String>(lastPushedHlc);
    }
    if (!nullToAbsent || lastSyncAt != null) {
      map['last_sync_at'] = Variable<int>(lastSyncAt);
    }
    map['is_revoked'] = Variable<int>(isRevoked);
    map['device_role'] = Variable<String>(deviceRole);
    if (!nullToAbsent || vpnHost != null) {
      map['vpn_host'] = Variable<String>(vpnHost);
    }
    map['vpn_port'] = Variable<int>(vpnPort);
    map['fallback_mirror_enabled'] = Variable<int>(fallbackMirrorEnabled);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  PairedDevicesCompanion toCompanion(bool nullToAbsent) {
    return PairedDevicesCompanion(
      deviceId: Value(deviceId),
      deviceName: Value(deviceName),
      platform: Value(platform),
      certFingerprintSha256: Value(certFingerprintSha256),
      lastKnownIp: lastKnownIp == null && nullToAbsent
          ? const Value.absent()
          : Value(lastKnownIp),
      lastKnownPort: lastKnownPort == null && nullToAbsent
          ? const Value.absent()
          : Value(lastKnownPort),
      macAddress: macAddress == null && nullToAbsent
          ? const Value.absent()
          : Value(macAddress),
      lastPulledHlc: lastPulledHlc == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPulledHlc),
      lastPushedHlc: lastPushedHlc == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPushedHlc),
      lastSyncAt: lastSyncAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastSyncAt),
      isRevoked: Value(isRevoked),
      deviceRole: Value(deviceRole),
      vpnHost: vpnHost == null && nullToAbsent
          ? const Value.absent()
          : Value(vpnHost),
      vpnPort: Value(vpnPort),
      fallbackMirrorEnabled: Value(fallbackMirrorEnabled),
      createdAt: Value(createdAt),
    );
  }

  factory PairedDevice.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PairedDevice(
      deviceId: serializer.fromJson<String>(json['deviceId']),
      deviceName: serializer.fromJson<String>(json['deviceName']),
      platform: serializer.fromJson<String>(json['platform']),
      certFingerprintSha256: serializer.fromJson<String>(
        json['certFingerprintSha256'],
      ),
      lastKnownIp: serializer.fromJson<String?>(json['lastKnownIp']),
      lastKnownPort: serializer.fromJson<int?>(json['lastKnownPort']),
      macAddress: serializer.fromJson<String?>(json['macAddress']),
      lastPulledHlc: serializer.fromJson<String?>(json['lastPulledHlc']),
      lastPushedHlc: serializer.fromJson<String?>(json['lastPushedHlc']),
      lastSyncAt: serializer.fromJson<int?>(json['lastSyncAt']),
      isRevoked: serializer.fromJson<int>(json['isRevoked']),
      deviceRole: serializer.fromJson<String>(json['deviceRole']),
      vpnHost: serializer.fromJson<String?>(json['vpnHost']),
      vpnPort: serializer.fromJson<int>(json['vpnPort']),
      fallbackMirrorEnabled: serializer.fromJson<int>(
        json['fallbackMirrorEnabled'],
      ),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'deviceId': serializer.toJson<String>(deviceId),
      'deviceName': serializer.toJson<String>(deviceName),
      'platform': serializer.toJson<String>(platform),
      'certFingerprintSha256': serializer.toJson<String>(certFingerprintSha256),
      'lastKnownIp': serializer.toJson<String?>(lastKnownIp),
      'lastKnownPort': serializer.toJson<int?>(lastKnownPort),
      'macAddress': serializer.toJson<String?>(macAddress),
      'lastPulledHlc': serializer.toJson<String?>(lastPulledHlc),
      'lastPushedHlc': serializer.toJson<String?>(lastPushedHlc),
      'lastSyncAt': serializer.toJson<int?>(lastSyncAt),
      'isRevoked': serializer.toJson<int>(isRevoked),
      'deviceRole': serializer.toJson<String>(deviceRole),
      'vpnHost': serializer.toJson<String?>(vpnHost),
      'vpnPort': serializer.toJson<int>(vpnPort),
      'fallbackMirrorEnabled': serializer.toJson<int>(fallbackMirrorEnabled),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  PairedDevice copyWith({
    String? deviceId,
    String? deviceName,
    String? platform,
    String? certFingerprintSha256,
    Value<String?> lastKnownIp = const Value.absent(),
    Value<int?> lastKnownPort = const Value.absent(),
    Value<String?> macAddress = const Value.absent(),
    Value<String?> lastPulledHlc = const Value.absent(),
    Value<String?> lastPushedHlc = const Value.absent(),
    Value<int?> lastSyncAt = const Value.absent(),
    int? isRevoked,
    String? deviceRole,
    Value<String?> vpnHost = const Value.absent(),
    int? vpnPort,
    int? fallbackMirrorEnabled,
    int? createdAt,
  }) => PairedDevice(
    deviceId: deviceId ?? this.deviceId,
    deviceName: deviceName ?? this.deviceName,
    platform: platform ?? this.platform,
    certFingerprintSha256: certFingerprintSha256 ?? this.certFingerprintSha256,
    lastKnownIp: lastKnownIp.present ? lastKnownIp.value : this.lastKnownIp,
    lastKnownPort: lastKnownPort.present
        ? lastKnownPort.value
        : this.lastKnownPort,
    macAddress: macAddress.present ? macAddress.value : this.macAddress,
    lastPulledHlc: lastPulledHlc.present
        ? lastPulledHlc.value
        : this.lastPulledHlc,
    lastPushedHlc: lastPushedHlc.present
        ? lastPushedHlc.value
        : this.lastPushedHlc,
    lastSyncAt: lastSyncAt.present ? lastSyncAt.value : this.lastSyncAt,
    isRevoked: isRevoked ?? this.isRevoked,
    deviceRole: deviceRole ?? this.deviceRole,
    vpnHost: vpnHost.present ? vpnHost.value : this.vpnHost,
    vpnPort: vpnPort ?? this.vpnPort,
    fallbackMirrorEnabled: fallbackMirrorEnabled ?? this.fallbackMirrorEnabled,
    createdAt: createdAt ?? this.createdAt,
  );
  PairedDevice copyWithCompanion(PairedDevicesCompanion data) {
    return PairedDevice(
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      deviceName: data.deviceName.present
          ? data.deviceName.value
          : this.deviceName,
      platform: data.platform.present ? data.platform.value : this.platform,
      certFingerprintSha256: data.certFingerprintSha256.present
          ? data.certFingerprintSha256.value
          : this.certFingerprintSha256,
      lastKnownIp: data.lastKnownIp.present
          ? data.lastKnownIp.value
          : this.lastKnownIp,
      lastKnownPort: data.lastKnownPort.present
          ? data.lastKnownPort.value
          : this.lastKnownPort,
      macAddress: data.macAddress.present
          ? data.macAddress.value
          : this.macAddress,
      lastPulledHlc: data.lastPulledHlc.present
          ? data.lastPulledHlc.value
          : this.lastPulledHlc,
      lastPushedHlc: data.lastPushedHlc.present
          ? data.lastPushedHlc.value
          : this.lastPushedHlc,
      lastSyncAt: data.lastSyncAt.present
          ? data.lastSyncAt.value
          : this.lastSyncAt,
      isRevoked: data.isRevoked.present ? data.isRevoked.value : this.isRevoked,
      deviceRole: data.deviceRole.present
          ? data.deviceRole.value
          : this.deviceRole,
      vpnHost: data.vpnHost.present ? data.vpnHost.value : this.vpnHost,
      vpnPort: data.vpnPort.present ? data.vpnPort.value : this.vpnPort,
      fallbackMirrorEnabled: data.fallbackMirrorEnabled.present
          ? data.fallbackMirrorEnabled.value
          : this.fallbackMirrorEnabled,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PairedDevice(')
          ..write('deviceId: $deviceId, ')
          ..write('deviceName: $deviceName, ')
          ..write('platform: $platform, ')
          ..write('certFingerprintSha256: $certFingerprintSha256, ')
          ..write('lastKnownIp: $lastKnownIp, ')
          ..write('lastKnownPort: $lastKnownPort, ')
          ..write('macAddress: $macAddress, ')
          ..write('lastPulledHlc: $lastPulledHlc, ')
          ..write('lastPushedHlc: $lastPushedHlc, ')
          ..write('lastSyncAt: $lastSyncAt, ')
          ..write('isRevoked: $isRevoked, ')
          ..write('deviceRole: $deviceRole, ')
          ..write('vpnHost: $vpnHost, ')
          ..write('vpnPort: $vpnPort, ')
          ..write('fallbackMirrorEnabled: $fallbackMirrorEnabled, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    deviceId,
    deviceName,
    platform,
    certFingerprintSha256,
    lastKnownIp,
    lastKnownPort,
    macAddress,
    lastPulledHlc,
    lastPushedHlc,
    lastSyncAt,
    isRevoked,
    deviceRole,
    vpnHost,
    vpnPort,
    fallbackMirrorEnabled,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PairedDevice &&
          other.deviceId == this.deviceId &&
          other.deviceName == this.deviceName &&
          other.platform == this.platform &&
          other.certFingerprintSha256 == this.certFingerprintSha256 &&
          other.lastKnownIp == this.lastKnownIp &&
          other.lastKnownPort == this.lastKnownPort &&
          other.macAddress == this.macAddress &&
          other.lastPulledHlc == this.lastPulledHlc &&
          other.lastPushedHlc == this.lastPushedHlc &&
          other.lastSyncAt == this.lastSyncAt &&
          other.isRevoked == this.isRevoked &&
          other.deviceRole == this.deviceRole &&
          other.vpnHost == this.vpnHost &&
          other.vpnPort == this.vpnPort &&
          other.fallbackMirrorEnabled == this.fallbackMirrorEnabled &&
          other.createdAt == this.createdAt);
}

class PairedDevicesCompanion extends UpdateCompanion<PairedDevice> {
  final Value<String> deviceId;
  final Value<String> deviceName;
  final Value<String> platform;
  final Value<String> certFingerprintSha256;
  final Value<String?> lastKnownIp;
  final Value<int?> lastKnownPort;
  final Value<String?> macAddress;
  final Value<String?> lastPulledHlc;
  final Value<String?> lastPushedHlc;
  final Value<int?> lastSyncAt;
  final Value<int> isRevoked;
  final Value<String> deviceRole;
  final Value<String?> vpnHost;
  final Value<int> vpnPort;
  final Value<int> fallbackMirrorEnabled;
  final Value<int> createdAt;
  final Value<int> rowid;
  const PairedDevicesCompanion({
    this.deviceId = const Value.absent(),
    this.deviceName = const Value.absent(),
    this.platform = const Value.absent(),
    this.certFingerprintSha256 = const Value.absent(),
    this.lastKnownIp = const Value.absent(),
    this.lastKnownPort = const Value.absent(),
    this.macAddress = const Value.absent(),
    this.lastPulledHlc = const Value.absent(),
    this.lastPushedHlc = const Value.absent(),
    this.lastSyncAt = const Value.absent(),
    this.isRevoked = const Value.absent(),
    this.deviceRole = const Value.absent(),
    this.vpnHost = const Value.absent(),
    this.vpnPort = const Value.absent(),
    this.fallbackMirrorEnabled = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PairedDevicesCompanion.insert({
    required String deviceId,
    required String deviceName,
    required String platform,
    required String certFingerprintSha256,
    this.lastKnownIp = const Value.absent(),
    this.lastKnownPort = const Value.absent(),
    this.macAddress = const Value.absent(),
    this.lastPulledHlc = const Value.absent(),
    this.lastPushedHlc = const Value.absent(),
    this.lastSyncAt = const Value.absent(),
    this.isRevoked = const Value.absent(),
    this.deviceRole = const Value.absent(),
    this.vpnHost = const Value.absent(),
    this.vpnPort = const Value.absent(),
    this.fallbackMirrorEnabled = const Value.absent(),
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : deviceId = Value(deviceId),
       deviceName = Value(deviceName),
       platform = Value(platform),
       certFingerprintSha256 = Value(certFingerprintSha256),
       createdAt = Value(createdAt);
  static Insertable<PairedDevice> custom({
    Expression<String>? deviceId,
    Expression<String>? deviceName,
    Expression<String>? platform,
    Expression<String>? certFingerprintSha256,
    Expression<String>? lastKnownIp,
    Expression<int>? lastKnownPort,
    Expression<String>? macAddress,
    Expression<String>? lastPulledHlc,
    Expression<String>? lastPushedHlc,
    Expression<int>? lastSyncAt,
    Expression<int>? isRevoked,
    Expression<String>? deviceRole,
    Expression<String>? vpnHost,
    Expression<int>? vpnPort,
    Expression<int>? fallbackMirrorEnabled,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (deviceId != null) 'device_id': deviceId,
      if (deviceName != null) 'device_name': deviceName,
      if (platform != null) 'platform': platform,
      if (certFingerprintSha256 != null)
        'cert_fingerprint_sha256': certFingerprintSha256,
      if (lastKnownIp != null) 'last_known_ip': lastKnownIp,
      if (lastKnownPort != null) 'last_known_port': lastKnownPort,
      if (macAddress != null) 'mac_address': macAddress,
      if (lastPulledHlc != null) 'last_pulled_hlc': lastPulledHlc,
      if (lastPushedHlc != null) 'last_pushed_hlc': lastPushedHlc,
      if (lastSyncAt != null) 'last_sync_at': lastSyncAt,
      if (isRevoked != null) 'is_revoked': isRevoked,
      if (deviceRole != null) 'device_role': deviceRole,
      if (vpnHost != null) 'vpn_host': vpnHost,
      if (vpnPort != null) 'vpn_port': vpnPort,
      if (fallbackMirrorEnabled != null)
        'fallback_mirror_enabled': fallbackMirrorEnabled,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PairedDevicesCompanion copyWith({
    Value<String>? deviceId,
    Value<String>? deviceName,
    Value<String>? platform,
    Value<String>? certFingerprintSha256,
    Value<String?>? lastKnownIp,
    Value<int?>? lastKnownPort,
    Value<String?>? macAddress,
    Value<String?>? lastPulledHlc,
    Value<String?>? lastPushedHlc,
    Value<int?>? lastSyncAt,
    Value<int>? isRevoked,
    Value<String>? deviceRole,
    Value<String?>? vpnHost,
    Value<int>? vpnPort,
    Value<int>? fallbackMirrorEnabled,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return PairedDevicesCompanion(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      platform: platform ?? this.platform,
      certFingerprintSha256:
          certFingerprintSha256 ?? this.certFingerprintSha256,
      lastKnownIp: lastKnownIp ?? this.lastKnownIp,
      lastKnownPort: lastKnownPort ?? this.lastKnownPort,
      macAddress: macAddress ?? this.macAddress,
      lastPulledHlc: lastPulledHlc ?? this.lastPulledHlc,
      lastPushedHlc: lastPushedHlc ?? this.lastPushedHlc,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      isRevoked: isRevoked ?? this.isRevoked,
      deviceRole: deviceRole ?? this.deviceRole,
      vpnHost: vpnHost ?? this.vpnHost,
      vpnPort: vpnPort ?? this.vpnPort,
      fallbackMirrorEnabled:
          fallbackMirrorEnabled ?? this.fallbackMirrorEnabled,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (deviceName.present) {
      map['device_name'] = Variable<String>(deviceName.value);
    }
    if (platform.present) {
      map['platform'] = Variable<String>(platform.value);
    }
    if (certFingerprintSha256.present) {
      map['cert_fingerprint_sha256'] = Variable<String>(
        certFingerprintSha256.value,
      );
    }
    if (lastKnownIp.present) {
      map['last_known_ip'] = Variable<String>(lastKnownIp.value);
    }
    if (lastKnownPort.present) {
      map['last_known_port'] = Variable<int>(lastKnownPort.value);
    }
    if (macAddress.present) {
      map['mac_address'] = Variable<String>(macAddress.value);
    }
    if (lastPulledHlc.present) {
      map['last_pulled_hlc'] = Variable<String>(lastPulledHlc.value);
    }
    if (lastPushedHlc.present) {
      map['last_pushed_hlc'] = Variable<String>(lastPushedHlc.value);
    }
    if (lastSyncAt.present) {
      map['last_sync_at'] = Variable<int>(lastSyncAt.value);
    }
    if (isRevoked.present) {
      map['is_revoked'] = Variable<int>(isRevoked.value);
    }
    if (deviceRole.present) {
      map['device_role'] = Variable<String>(deviceRole.value);
    }
    if (vpnHost.present) {
      map['vpn_host'] = Variable<String>(vpnHost.value);
    }
    if (vpnPort.present) {
      map['vpn_port'] = Variable<int>(vpnPort.value);
    }
    if (fallbackMirrorEnabled.present) {
      map['fallback_mirror_enabled'] = Variable<int>(
        fallbackMirrorEnabled.value,
      );
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PairedDevicesCompanion(')
          ..write('deviceId: $deviceId, ')
          ..write('deviceName: $deviceName, ')
          ..write('platform: $platform, ')
          ..write('certFingerprintSha256: $certFingerprintSha256, ')
          ..write('lastKnownIp: $lastKnownIp, ')
          ..write('lastKnownPort: $lastKnownPort, ')
          ..write('macAddress: $macAddress, ')
          ..write('lastPulledHlc: $lastPulledHlc, ')
          ..write('lastPushedHlc: $lastPushedHlc, ')
          ..write('lastSyncAt: $lastSyncAt, ')
          ..write('isRevoked: $isRevoked, ')
          ..write('deviceRole: $deviceRole, ')
          ..write('vpnHost: $vpnHost, ')
          ..write('vpnPort: $vpnPort, ')
          ..write('fallbackMirrorEnabled: $fallbackMirrorEnabled, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncChangelogsTable extends SyncChangelogs
    with TableInfo<$SyncChangelogsTable, SyncChange> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncChangelogsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _seqIdMeta = const VerificationMeta('seqId');
  @override
  late final GeneratedColumn<int> seqId = GeneratedColumn<int>(
    'seq_id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _hlcTsMeta = const VerificationMeta('hlcTs');
  @override
  late final GeneratedColumn<String> hlcTs = GeneratedColumn<String>(
    'hlc_ts',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _entityTypeMeta = const VerificationMeta(
    'entityType',
  );
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
    'entity_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _operationMeta = const VerificationMeta(
    'operation',
  );
  @override
  late final GeneratedColumn<String> operation = GeneratedColumn<String>(
    'operation',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    seqId,
    hlcTs,
    entityType,
    entityId,
    operation,
    payloadJson,
    originDeviceId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_changelog';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncChange> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('seq_id')) {
      context.handle(
        _seqIdMeta,
        seqId.isAcceptableOrUnknown(data['seq_id']!, _seqIdMeta),
      );
    }
    if (data.containsKey('hlc_ts')) {
      context.handle(
        _hlcTsMeta,
        hlcTs.isAcceptableOrUnknown(data['hlc_ts']!, _hlcTsMeta),
      );
    } else if (isInserting) {
      context.missing(_hlcTsMeta);
    }
    if (data.containsKey('entity_type')) {
      context.handle(
        _entityTypeMeta,
        entityType.isAcceptableOrUnknown(data['entity_type']!, _entityTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_entityTypeMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('operation')) {
      context.handle(
        _operationMeta,
        operation.isAcceptableOrUnknown(data['operation']!, _operationMeta),
      );
    } else if (isInserting) {
      context.missing(_operationMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {seqId};
  @override
  SyncChange map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncChange(
      seqId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}seq_id'],
      )!,
      hlcTs: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_ts'],
      )!,
      entityType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_type'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      operation: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}operation'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
    );
  }

  @override
  $SyncChangelogsTable createAlias(String alias) {
    return $SyncChangelogsTable(attachedDatabase, alias);
  }
}

class SyncChange extends DataClass implements Insertable<SyncChange> {
  final int seqId;
  final String hlcTs;
  final String entityType;
  final String entityId;
  final String operation;
  final String payloadJson;
  final String originDeviceId;
  const SyncChange({
    required this.seqId,
    required this.hlcTs,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.payloadJson,
    required this.originDeviceId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['seq_id'] = Variable<int>(seqId);
    map['hlc_ts'] = Variable<String>(hlcTs);
    map['entity_type'] = Variable<String>(entityType);
    map['entity_id'] = Variable<String>(entityId);
    map['operation'] = Variable<String>(operation);
    map['payload_json'] = Variable<String>(payloadJson);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    return map;
  }

  SyncChangelogsCompanion toCompanion(bool nullToAbsent) {
    return SyncChangelogsCompanion(
      seqId: Value(seqId),
      hlcTs: Value(hlcTs),
      entityType: Value(entityType),
      entityId: Value(entityId),
      operation: Value(operation),
      payloadJson: Value(payloadJson),
      originDeviceId: Value(originDeviceId),
    );
  }

  factory SyncChange.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncChange(
      seqId: serializer.fromJson<int>(json['seqId']),
      hlcTs: serializer.fromJson<String>(json['hlcTs']),
      entityType: serializer.fromJson<String>(json['entityType']),
      entityId: serializer.fromJson<String>(json['entityId']),
      operation: serializer.fromJson<String>(json['operation']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'seqId': serializer.toJson<int>(seqId),
      'hlcTs': serializer.toJson<String>(hlcTs),
      'entityType': serializer.toJson<String>(entityType),
      'entityId': serializer.toJson<String>(entityId),
      'operation': serializer.toJson<String>(operation),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
    };
  }

  SyncChange copyWith({
    int? seqId,
    String? hlcTs,
    String? entityType,
    String? entityId,
    String? operation,
    String? payloadJson,
    String? originDeviceId,
  }) => SyncChange(
    seqId: seqId ?? this.seqId,
    hlcTs: hlcTs ?? this.hlcTs,
    entityType: entityType ?? this.entityType,
    entityId: entityId ?? this.entityId,
    operation: operation ?? this.operation,
    payloadJson: payloadJson ?? this.payloadJson,
    originDeviceId: originDeviceId ?? this.originDeviceId,
  );
  SyncChange copyWithCompanion(SyncChangelogsCompanion data) {
    return SyncChange(
      seqId: data.seqId.present ? data.seqId.value : this.seqId,
      hlcTs: data.hlcTs.present ? data.hlcTs.value : this.hlcTs,
      entityType: data.entityType.present
          ? data.entityType.value
          : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      operation: data.operation.present ? data.operation.value : this.operation,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncChange(')
          ..write('seqId: $seqId, ')
          ..write('hlcTs: $hlcTs, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('operation: $operation, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('originDeviceId: $originDeviceId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    seqId,
    hlcTs,
    entityType,
    entityId,
    operation,
    payloadJson,
    originDeviceId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncChange &&
          other.seqId == this.seqId &&
          other.hlcTs == this.hlcTs &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.operation == this.operation &&
          other.payloadJson == this.payloadJson &&
          other.originDeviceId == this.originDeviceId);
}

class SyncChangelogsCompanion extends UpdateCompanion<SyncChange> {
  final Value<int> seqId;
  final Value<String> hlcTs;
  final Value<String> entityType;
  final Value<String> entityId;
  final Value<String> operation;
  final Value<String> payloadJson;
  final Value<String> originDeviceId;
  const SyncChangelogsCompanion({
    this.seqId = const Value.absent(),
    this.hlcTs = const Value.absent(),
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.operation = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.originDeviceId = const Value.absent(),
  });
  SyncChangelogsCompanion.insert({
    this.seqId = const Value.absent(),
    required String hlcTs,
    required String entityType,
    required String entityId,
    required String operation,
    required String payloadJson,
    required String originDeviceId,
  }) : hlcTs = Value(hlcTs),
       entityType = Value(entityType),
       entityId = Value(entityId),
       operation = Value(operation),
       payloadJson = Value(payloadJson),
       originDeviceId = Value(originDeviceId);
  static Insertable<SyncChange> custom({
    Expression<int>? seqId,
    Expression<String>? hlcTs,
    Expression<String>? entityType,
    Expression<String>? entityId,
    Expression<String>? operation,
    Expression<String>? payloadJson,
    Expression<String>? originDeviceId,
  }) {
    return RawValuesInsertable({
      if (seqId != null) 'seq_id': seqId,
      if (hlcTs != null) 'hlc_ts': hlcTs,
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (operation != null) 'operation': operation,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
    });
  }

  SyncChangelogsCompanion copyWith({
    Value<int>? seqId,
    Value<String>? hlcTs,
    Value<String>? entityType,
    Value<String>? entityId,
    Value<String>? operation,
    Value<String>? payloadJson,
    Value<String>? originDeviceId,
  }) {
    return SyncChangelogsCompanion(
      seqId: seqId ?? this.seqId,
      hlcTs: hlcTs ?? this.hlcTs,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      operation: operation ?? this.operation,
      payloadJson: payloadJson ?? this.payloadJson,
      originDeviceId: originDeviceId ?? this.originDeviceId,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (seqId.present) {
      map['seq_id'] = Variable<int>(seqId.value);
    }
    if (hlcTs.present) {
      map['hlc_ts'] = Variable<String>(hlcTs.value);
    }
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (operation.present) {
      map['operation'] = Variable<String>(operation.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncChangelogsCompanion(')
          ..write('seqId: $seqId, ')
          ..write('hlcTs: $hlcTs, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('operation: $operation, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('originDeviceId: $originDeviceId')
          ..write(')'))
        .toString();
  }
}

class $SyncBlobQueuesTable extends SyncBlobQueues
    with TableInfo<$SyncBlobQueuesTable, SyncBlobTask> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncBlobQueuesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _blobUuidMeta = const VerificationMeta(
    'blobUuid',
  );
  @override
  late final GeneratedColumn<String> blobUuid = GeneratedColumn<String>(
    'blob_uuid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetDeviceIdMeta = const VerificationMeta(
    'targetDeviceId',
  );
  @override
  late final GeneratedColumn<String> targetDeviceId = GeneratedColumn<String>(
    'target_device_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _totalBytesMeta = const VerificationMeta(
    'totalBytes',
  );
  @override
  late final GeneratedColumn<int> totalBytes = GeneratedColumn<int>(
    'total_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _transferredBytesMeta = const VerificationMeta(
    'transferredBytes',
  );
  @override
  late final GeneratedColumn<int> transferredBytes = GeneratedColumn<int>(
    'transferred_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _priorityMeta = const VerificationMeta(
    'priority',
  );
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
    'priority',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(10),
  );
  static const VerificationMeta _retryCountMeta = const VerificationMeta(
    'retryCount',
  );
  @override
  late final GeneratedColumn<int> retryCount = GeneratedColumn<int>(
    'retry_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('queued'),
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    blobUuid,
    direction,
    targetDeviceId,
    totalBytes,
    transferredBytes,
    priority,
    retryCount,
    status,
    lastError,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_blob_queue';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncBlobTask> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('blob_uuid')) {
      context.handle(
        _blobUuidMeta,
        blobUuid.isAcceptableOrUnknown(data['blob_uuid']!, _blobUuidMeta),
      );
    } else if (isInserting) {
      context.missing(_blobUuidMeta);
    }
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    } else if (isInserting) {
      context.missing(_directionMeta);
    }
    if (data.containsKey('target_device_id')) {
      context.handle(
        _targetDeviceIdMeta,
        targetDeviceId.isAcceptableOrUnknown(
          data['target_device_id']!,
          _targetDeviceIdMeta,
        ),
      );
    }
    if (data.containsKey('total_bytes')) {
      context.handle(
        _totalBytesMeta,
        totalBytes.isAcceptableOrUnknown(data['total_bytes']!, _totalBytesMeta),
      );
    } else if (isInserting) {
      context.missing(_totalBytesMeta);
    }
    if (data.containsKey('transferred_bytes')) {
      context.handle(
        _transferredBytesMeta,
        transferredBytes.isAcceptableOrUnknown(
          data['transferred_bytes']!,
          _transferredBytesMeta,
        ),
      );
    }
    if (data.containsKey('priority')) {
      context.handle(
        _priorityMeta,
        priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta),
      );
    }
    if (data.containsKey('retry_count')) {
      context.handle(
        _retryCountMeta,
        retryCount.isAcceptableOrUnknown(data['retry_count']!, _retryCountMeta),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {blobUuid, direction};
  @override
  SyncBlobTask map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncBlobTask(
      blobUuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}blob_uuid'],
      )!,
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      targetDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_device_id'],
      ),
      totalBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_bytes'],
      )!,
      transferredBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}transferred_bytes'],
      )!,
      priority: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}priority'],
      )!,
      retryCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}retry_count'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SyncBlobQueuesTable createAlias(String alias) {
    return $SyncBlobQueuesTable(attachedDatabase, alias);
  }
}

class SyncBlobTask extends DataClass implements Insertable<SyncBlobTask> {
  final String blobUuid;
  final String direction;
  final String? targetDeviceId;
  final int totalBytes;
  final int transferredBytes;
  final int priority;
  final int retryCount;
  final String status;
  final String? lastError;
  final int updatedAt;
  const SyncBlobTask({
    required this.blobUuid,
    required this.direction,
    this.targetDeviceId,
    required this.totalBytes,
    required this.transferredBytes,
    required this.priority,
    required this.retryCount,
    required this.status,
    this.lastError,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['blob_uuid'] = Variable<String>(blobUuid);
    map['direction'] = Variable<String>(direction);
    if (!nullToAbsent || targetDeviceId != null) {
      map['target_device_id'] = Variable<String>(targetDeviceId);
    }
    map['total_bytes'] = Variable<int>(totalBytes);
    map['transferred_bytes'] = Variable<int>(transferredBytes);
    map['priority'] = Variable<int>(priority);
    map['retry_count'] = Variable<int>(retryCount);
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SyncBlobQueuesCompanion toCompanion(bool nullToAbsent) {
    return SyncBlobQueuesCompanion(
      blobUuid: Value(blobUuid),
      direction: Value(direction),
      targetDeviceId: targetDeviceId == null && nullToAbsent
          ? const Value.absent()
          : Value(targetDeviceId),
      totalBytes: Value(totalBytes),
      transferredBytes: Value(transferredBytes),
      priority: Value(priority),
      retryCount: Value(retryCount),
      status: Value(status),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
      updatedAt: Value(updatedAt),
    );
  }

  factory SyncBlobTask.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncBlobTask(
      blobUuid: serializer.fromJson<String>(json['blobUuid']),
      direction: serializer.fromJson<String>(json['direction']),
      targetDeviceId: serializer.fromJson<String?>(json['targetDeviceId']),
      totalBytes: serializer.fromJson<int>(json['totalBytes']),
      transferredBytes: serializer.fromJson<int>(json['transferredBytes']),
      priority: serializer.fromJson<int>(json['priority']),
      retryCount: serializer.fromJson<int>(json['retryCount']),
      status: serializer.fromJson<String>(json['status']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'blobUuid': serializer.toJson<String>(blobUuid),
      'direction': serializer.toJson<String>(direction),
      'targetDeviceId': serializer.toJson<String?>(targetDeviceId),
      'totalBytes': serializer.toJson<int>(totalBytes),
      'transferredBytes': serializer.toJson<int>(transferredBytes),
      'priority': serializer.toJson<int>(priority),
      'retryCount': serializer.toJson<int>(retryCount),
      'status': serializer.toJson<String>(status),
      'lastError': serializer.toJson<String?>(lastError),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  SyncBlobTask copyWith({
    String? blobUuid,
    String? direction,
    Value<String?> targetDeviceId = const Value.absent(),
    int? totalBytes,
    int? transferredBytes,
    int? priority,
    int? retryCount,
    String? status,
    Value<String?> lastError = const Value.absent(),
    int? updatedAt,
  }) => SyncBlobTask(
    blobUuid: blobUuid ?? this.blobUuid,
    direction: direction ?? this.direction,
    targetDeviceId: targetDeviceId.present
        ? targetDeviceId.value
        : this.targetDeviceId,
    totalBytes: totalBytes ?? this.totalBytes,
    transferredBytes: transferredBytes ?? this.transferredBytes,
    priority: priority ?? this.priority,
    retryCount: retryCount ?? this.retryCount,
    status: status ?? this.status,
    lastError: lastError.present ? lastError.value : this.lastError,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  SyncBlobTask copyWithCompanion(SyncBlobQueuesCompanion data) {
    return SyncBlobTask(
      blobUuid: data.blobUuid.present ? data.blobUuid.value : this.blobUuid,
      direction: data.direction.present ? data.direction.value : this.direction,
      targetDeviceId: data.targetDeviceId.present
          ? data.targetDeviceId.value
          : this.targetDeviceId,
      totalBytes: data.totalBytes.present
          ? data.totalBytes.value
          : this.totalBytes,
      transferredBytes: data.transferredBytes.present
          ? data.transferredBytes.value
          : this.transferredBytes,
      priority: data.priority.present ? data.priority.value : this.priority,
      retryCount: data.retryCount.present
          ? data.retryCount.value
          : this.retryCount,
      status: data.status.present ? data.status.value : this.status,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncBlobTask(')
          ..write('blobUuid: $blobUuid, ')
          ..write('direction: $direction, ')
          ..write('targetDeviceId: $targetDeviceId, ')
          ..write('totalBytes: $totalBytes, ')
          ..write('transferredBytes: $transferredBytes, ')
          ..write('priority: $priority, ')
          ..write('retryCount: $retryCount, ')
          ..write('status: $status, ')
          ..write('lastError: $lastError, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    blobUuid,
    direction,
    targetDeviceId,
    totalBytes,
    transferredBytes,
    priority,
    retryCount,
    status,
    lastError,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncBlobTask &&
          other.blobUuid == this.blobUuid &&
          other.direction == this.direction &&
          other.targetDeviceId == this.targetDeviceId &&
          other.totalBytes == this.totalBytes &&
          other.transferredBytes == this.transferredBytes &&
          other.priority == this.priority &&
          other.retryCount == this.retryCount &&
          other.status == this.status &&
          other.lastError == this.lastError &&
          other.updatedAt == this.updatedAt);
}

class SyncBlobQueuesCompanion extends UpdateCompanion<SyncBlobTask> {
  final Value<String> blobUuid;
  final Value<String> direction;
  final Value<String?> targetDeviceId;
  final Value<int> totalBytes;
  final Value<int> transferredBytes;
  final Value<int> priority;
  final Value<int> retryCount;
  final Value<String> status;
  final Value<String?> lastError;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SyncBlobQueuesCompanion({
    this.blobUuid = const Value.absent(),
    this.direction = const Value.absent(),
    this.targetDeviceId = const Value.absent(),
    this.totalBytes = const Value.absent(),
    this.transferredBytes = const Value.absent(),
    this.priority = const Value.absent(),
    this.retryCount = const Value.absent(),
    this.status = const Value.absent(),
    this.lastError = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncBlobQueuesCompanion.insert({
    required String blobUuid,
    required String direction,
    this.targetDeviceId = const Value.absent(),
    required int totalBytes,
    this.transferredBytes = const Value.absent(),
    this.priority = const Value.absent(),
    this.retryCount = const Value.absent(),
    this.status = const Value.absent(),
    this.lastError = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : blobUuid = Value(blobUuid),
       direction = Value(direction),
       totalBytes = Value(totalBytes),
       updatedAt = Value(updatedAt);
  static Insertable<SyncBlobTask> custom({
    Expression<String>? blobUuid,
    Expression<String>? direction,
    Expression<String>? targetDeviceId,
    Expression<int>? totalBytes,
    Expression<int>? transferredBytes,
    Expression<int>? priority,
    Expression<int>? retryCount,
    Expression<String>? status,
    Expression<String>? lastError,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (blobUuid != null) 'blob_uuid': blobUuid,
      if (direction != null) 'direction': direction,
      if (targetDeviceId != null) 'target_device_id': targetDeviceId,
      if (totalBytes != null) 'total_bytes': totalBytes,
      if (transferredBytes != null) 'transferred_bytes': transferredBytes,
      if (priority != null) 'priority': priority,
      if (retryCount != null) 'retry_count': retryCount,
      if (status != null) 'status': status,
      if (lastError != null) 'last_error': lastError,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncBlobQueuesCompanion copyWith({
    Value<String>? blobUuid,
    Value<String>? direction,
    Value<String?>? targetDeviceId,
    Value<int>? totalBytes,
    Value<int>? transferredBytes,
    Value<int>? priority,
    Value<int>? retryCount,
    Value<String>? status,
    Value<String?>? lastError,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return SyncBlobQueuesCompanion(
      blobUuid: blobUuid ?? this.blobUuid,
      direction: direction ?? this.direction,
      targetDeviceId: targetDeviceId ?? this.targetDeviceId,
      totalBytes: totalBytes ?? this.totalBytes,
      transferredBytes: transferredBytes ?? this.transferredBytes,
      priority: priority ?? this.priority,
      retryCount: retryCount ?? this.retryCount,
      status: status ?? this.status,
      lastError: lastError ?? this.lastError,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (blobUuid.present) {
      map['blob_uuid'] = Variable<String>(blobUuid.value);
    }
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (targetDeviceId.present) {
      map['target_device_id'] = Variable<String>(targetDeviceId.value);
    }
    if (totalBytes.present) {
      map['total_bytes'] = Variable<int>(totalBytes.value);
    }
    if (transferredBytes.present) {
      map['transferred_bytes'] = Variable<int>(transferredBytes.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (retryCount.present) {
      map['retry_count'] = Variable<int>(retryCount.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncBlobQueuesCompanion(')
          ..write('blobUuid: $blobUuid, ')
          ..write('direction: $direction, ')
          ..write('targetDeviceId: $targetDeviceId, ')
          ..write('totalBytes: $totalBytes, ')
          ..write('transferredBytes: $transferredBytes, ')
          ..write('priority: $priority, ')
          ..write('retryCount: $retryCount, ')
          ..write('status: $status, ')
          ..write('lastError: $lastError, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncConflictsTable extends SyncConflicts
    with TableInfo<$SyncConflictsTable, SyncConflict> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncConflictsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityTypeMeta = const VerificationMeta(
    'entityType',
  );
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
    'entity_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fieldNameMeta = const VerificationMeta(
    'fieldName',
  );
  @override
  late final GeneratedColumn<String> fieldName = GeneratedColumn<String>(
    'field_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localValueJsonMeta = const VerificationMeta(
    'localValueJson',
  );
  @override
  late final GeneratedColumn<String> localValueJson = GeneratedColumn<String>(
    'local_value_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _remoteValueJsonMeta = const VerificationMeta(
    'remoteValueJson',
  );
  @override
  late final GeneratedColumn<String> remoteValueJson = GeneratedColumn<String>(
    'remote_value_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _remoteDeviceNameMeta = const VerificationMeta(
    'remoteDeviceName',
  );
  @override
  late final GeneratedColumn<String> remoteDeviceName = GeneratedColumn<String>(
    'remote_device_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _resolvedMeta = const VerificationMeta(
    'resolved',
  );
  @override
  late final GeneratedColumn<int> resolved = GeneratedColumn<int>(
    'resolved',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    entityType,
    entityId,
    fieldName,
    localValueJson,
    remoteValueJson,
    remoteDeviceName,
    resolved,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_conflicts';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncConflict> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('entity_type')) {
      context.handle(
        _entityTypeMeta,
        entityType.isAcceptableOrUnknown(data['entity_type']!, _entityTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_entityTypeMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('field_name')) {
      context.handle(
        _fieldNameMeta,
        fieldName.isAcceptableOrUnknown(data['field_name']!, _fieldNameMeta),
      );
    } else if (isInserting) {
      context.missing(_fieldNameMeta);
    }
    if (data.containsKey('local_value_json')) {
      context.handle(
        _localValueJsonMeta,
        localValueJson.isAcceptableOrUnknown(
          data['local_value_json']!,
          _localValueJsonMeta,
        ),
      );
    }
    if (data.containsKey('remote_value_json')) {
      context.handle(
        _remoteValueJsonMeta,
        remoteValueJson.isAcceptableOrUnknown(
          data['remote_value_json']!,
          _remoteValueJsonMeta,
        ),
      );
    }
    if (data.containsKey('remote_device_name')) {
      context.handle(
        _remoteDeviceNameMeta,
        remoteDeviceName.isAcceptableOrUnknown(
          data['remote_device_name']!,
          _remoteDeviceNameMeta,
        ),
      );
    }
    if (data.containsKey('resolved')) {
      context.handle(
        _resolvedMeta,
        resolved.isAcceptableOrUnknown(data['resolved']!, _resolvedMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SyncConflict map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncConflict(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      entityType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_type'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      fieldName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}field_name'],
      )!,
      localValueJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_value_json'],
      ),
      remoteValueJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}remote_value_json'],
      ),
      remoteDeviceName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}remote_device_name'],
      ),
      resolved: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}resolved'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SyncConflictsTable createAlias(String alias) {
    return $SyncConflictsTable(attachedDatabase, alias);
  }
}

class SyncConflict extends DataClass implements Insertable<SyncConflict> {
  final String id;
  final String entityType;
  final String entityId;
  final String fieldName;
  final String? localValueJson;
  final String? remoteValueJson;
  final String? remoteDeviceName;
  final int resolved;
  final int createdAt;
  const SyncConflict({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.fieldName,
    this.localValueJson,
    this.remoteValueJson,
    this.remoteDeviceName,
    required this.resolved,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['entity_type'] = Variable<String>(entityType);
    map['entity_id'] = Variable<String>(entityId);
    map['field_name'] = Variable<String>(fieldName);
    if (!nullToAbsent || localValueJson != null) {
      map['local_value_json'] = Variable<String>(localValueJson);
    }
    if (!nullToAbsent || remoteValueJson != null) {
      map['remote_value_json'] = Variable<String>(remoteValueJson);
    }
    if (!nullToAbsent || remoteDeviceName != null) {
      map['remote_device_name'] = Variable<String>(remoteDeviceName);
    }
    map['resolved'] = Variable<int>(resolved);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  SyncConflictsCompanion toCompanion(bool nullToAbsent) {
    return SyncConflictsCompanion(
      id: Value(id),
      entityType: Value(entityType),
      entityId: Value(entityId),
      fieldName: Value(fieldName),
      localValueJson: localValueJson == null && nullToAbsent
          ? const Value.absent()
          : Value(localValueJson),
      remoteValueJson: remoteValueJson == null && nullToAbsent
          ? const Value.absent()
          : Value(remoteValueJson),
      remoteDeviceName: remoteDeviceName == null && nullToAbsent
          ? const Value.absent()
          : Value(remoteDeviceName),
      resolved: Value(resolved),
      createdAt: Value(createdAt),
    );
  }

  factory SyncConflict.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncConflict(
      id: serializer.fromJson<String>(json['id']),
      entityType: serializer.fromJson<String>(json['entityType']),
      entityId: serializer.fromJson<String>(json['entityId']),
      fieldName: serializer.fromJson<String>(json['fieldName']),
      localValueJson: serializer.fromJson<String?>(json['localValueJson']),
      remoteValueJson: serializer.fromJson<String?>(json['remoteValueJson']),
      remoteDeviceName: serializer.fromJson<String?>(json['remoteDeviceName']),
      resolved: serializer.fromJson<int>(json['resolved']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'entityType': serializer.toJson<String>(entityType),
      'entityId': serializer.toJson<String>(entityId),
      'fieldName': serializer.toJson<String>(fieldName),
      'localValueJson': serializer.toJson<String?>(localValueJson),
      'remoteValueJson': serializer.toJson<String?>(remoteValueJson),
      'remoteDeviceName': serializer.toJson<String?>(remoteDeviceName),
      'resolved': serializer.toJson<int>(resolved),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  SyncConflict copyWith({
    String? id,
    String? entityType,
    String? entityId,
    String? fieldName,
    Value<String?> localValueJson = const Value.absent(),
    Value<String?> remoteValueJson = const Value.absent(),
    Value<String?> remoteDeviceName = const Value.absent(),
    int? resolved,
    int? createdAt,
  }) => SyncConflict(
    id: id ?? this.id,
    entityType: entityType ?? this.entityType,
    entityId: entityId ?? this.entityId,
    fieldName: fieldName ?? this.fieldName,
    localValueJson: localValueJson.present
        ? localValueJson.value
        : this.localValueJson,
    remoteValueJson: remoteValueJson.present
        ? remoteValueJson.value
        : this.remoteValueJson,
    remoteDeviceName: remoteDeviceName.present
        ? remoteDeviceName.value
        : this.remoteDeviceName,
    resolved: resolved ?? this.resolved,
    createdAt: createdAt ?? this.createdAt,
  );
  SyncConflict copyWithCompanion(SyncConflictsCompanion data) {
    return SyncConflict(
      id: data.id.present ? data.id.value : this.id,
      entityType: data.entityType.present
          ? data.entityType.value
          : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      fieldName: data.fieldName.present ? data.fieldName.value : this.fieldName,
      localValueJson: data.localValueJson.present
          ? data.localValueJson.value
          : this.localValueJson,
      remoteValueJson: data.remoteValueJson.present
          ? data.remoteValueJson.value
          : this.remoteValueJson,
      remoteDeviceName: data.remoteDeviceName.present
          ? data.remoteDeviceName.value
          : this.remoteDeviceName,
      resolved: data.resolved.present ? data.resolved.value : this.resolved,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncConflict(')
          ..write('id: $id, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('fieldName: $fieldName, ')
          ..write('localValueJson: $localValueJson, ')
          ..write('remoteValueJson: $remoteValueJson, ')
          ..write('remoteDeviceName: $remoteDeviceName, ')
          ..write('resolved: $resolved, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    entityType,
    entityId,
    fieldName,
    localValueJson,
    remoteValueJson,
    remoteDeviceName,
    resolved,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncConflict &&
          other.id == this.id &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.fieldName == this.fieldName &&
          other.localValueJson == this.localValueJson &&
          other.remoteValueJson == this.remoteValueJson &&
          other.remoteDeviceName == this.remoteDeviceName &&
          other.resolved == this.resolved &&
          other.createdAt == this.createdAt);
}

class SyncConflictsCompanion extends UpdateCompanion<SyncConflict> {
  final Value<String> id;
  final Value<String> entityType;
  final Value<String> entityId;
  final Value<String> fieldName;
  final Value<String?> localValueJson;
  final Value<String?> remoteValueJson;
  final Value<String?> remoteDeviceName;
  final Value<int> resolved;
  final Value<int> createdAt;
  final Value<int> rowid;
  const SyncConflictsCompanion({
    this.id = const Value.absent(),
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.fieldName = const Value.absent(),
    this.localValueJson = const Value.absent(),
    this.remoteValueJson = const Value.absent(),
    this.remoteDeviceName = const Value.absent(),
    this.resolved = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncConflictsCompanion.insert({
    required String id,
    required String entityType,
    required String entityId,
    required String fieldName,
    this.localValueJson = const Value.absent(),
    this.remoteValueJson = const Value.absent(),
    this.remoteDeviceName = const Value.absent(),
    this.resolved = const Value.absent(),
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       entityType = Value(entityType),
       entityId = Value(entityId),
       fieldName = Value(fieldName),
       createdAt = Value(createdAt);
  static Insertable<SyncConflict> custom({
    Expression<String>? id,
    Expression<String>? entityType,
    Expression<String>? entityId,
    Expression<String>? fieldName,
    Expression<String>? localValueJson,
    Expression<String>? remoteValueJson,
    Expression<String>? remoteDeviceName,
    Expression<int>? resolved,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (fieldName != null) 'field_name': fieldName,
      if (localValueJson != null) 'local_value_json': localValueJson,
      if (remoteValueJson != null) 'remote_value_json': remoteValueJson,
      if (remoteDeviceName != null) 'remote_device_name': remoteDeviceName,
      if (resolved != null) 'resolved': resolved,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncConflictsCompanion copyWith({
    Value<String>? id,
    Value<String>? entityType,
    Value<String>? entityId,
    Value<String>? fieldName,
    Value<String?>? localValueJson,
    Value<String?>? remoteValueJson,
    Value<String?>? remoteDeviceName,
    Value<int>? resolved,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return SyncConflictsCompanion(
      id: id ?? this.id,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      fieldName: fieldName ?? this.fieldName,
      localValueJson: localValueJson ?? this.localValueJson,
      remoteValueJson: remoteValueJson ?? this.remoteValueJson,
      remoteDeviceName: remoteDeviceName ?? this.remoteDeviceName,
      resolved: resolved ?? this.resolved,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (fieldName.present) {
      map['field_name'] = Variable<String>(fieldName.value);
    }
    if (localValueJson.present) {
      map['local_value_json'] = Variable<String>(localValueJson.value);
    }
    if (remoteValueJson.present) {
      map['remote_value_json'] = Variable<String>(remoteValueJson.value);
    }
    if (remoteDeviceName.present) {
      map['remote_device_name'] = Variable<String>(remoteDeviceName.value);
    }
    if (resolved.present) {
      map['resolved'] = Variable<int>(resolved.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncConflictsCompanion(')
          ..write('id: $id, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('fieldName: $fieldName, ')
          ..write('localValueJson: $localValueJson, ')
          ..write('remoteValueJson: $remoteValueJson, ')
          ..write('remoteDeviceName: $remoteDeviceName, ')
          ..write('resolved: $resolved, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SmartFoldersTable extends SmartFolders
    with TableInfo<$SmartFoldersTable, SmartFolder> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SmartFoldersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _workspaceIdMeta = const VerificationMeta(
    'workspaceId',
  );
  @override
  late final GeneratedColumn<String> workspaceId = GeneratedColumn<String>(
    'workspace_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES workspaces (id)',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _iconMeta = const VerificationMeta('icon');
  @override
  late final GeneratedColumn<String> icon = GeneratedColumn<String>(
    'icon',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _colorHexMeta = const VerificationMeta(
    'colorHex',
  );
  @override
  late final GeneratedColumn<String> colorHex = GeneratedColumn<String>(
    'color_hex',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _filterQueryJsonMeta = const VerificationMeta(
    'filterQueryJson',
  );
  @override
  late final GeneratedColumn<String> filterQueryJson = GeneratedColumn<String>(
    'filter_query_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    workspaceId,
    name,
    icon,
    colorHex,
    filterQueryJson,
    sortOrder,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'smart_folders';
  @override
  VerificationContext validateIntegrity(
    Insertable<SmartFolder> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('workspace_id')) {
      context.handle(
        _workspaceIdMeta,
        workspaceId.isAcceptableOrUnknown(
          data['workspace_id']!,
          _workspaceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_workspaceIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('icon')) {
      context.handle(
        _iconMeta,
        icon.isAcceptableOrUnknown(data['icon']!, _iconMeta),
      );
    }
    if (data.containsKey('color_hex')) {
      context.handle(
        _colorHexMeta,
        colorHex.isAcceptableOrUnknown(data['color_hex']!, _colorHexMeta),
      );
    }
    if (data.containsKey('filter_query_json')) {
      context.handle(
        _filterQueryJsonMeta,
        filterQueryJson.isAcceptableOrUnknown(
          data['filter_query_json']!,
          _filterQueryJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_filterQueryJsonMeta);
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SmartFolder map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SmartFolder(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      workspaceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}workspace_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      icon: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}icon'],
      ),
      colorHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}color_hex'],
      ),
      filterQueryJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}filter_query_json'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SmartFoldersTable createAlias(String alias) {
    return $SmartFoldersTable(attachedDatabase, alias);
  }
}

class SmartFolder extends DataClass implements Insertable<SmartFolder> {
  final String id;
  final String workspaceId;
  final String name;
  final String? icon;
  final String? colorHex;
  final String filterQueryJson;
  final int sortOrder;
  final int isDeleted;
  final String hlcUpdatedAt;
  final String originDeviceId;
  final int updatedAt;
  const SmartFolder({
    required this.id,
    required this.workspaceId,
    required this.name,
    this.icon,
    this.colorHex,
    required this.filterQueryJson,
    required this.sortOrder,
    required this.isDeleted,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['workspace_id'] = Variable<String>(workspaceId);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || icon != null) {
      map['icon'] = Variable<String>(icon);
    }
    if (!nullToAbsent || colorHex != null) {
      map['color_hex'] = Variable<String>(colorHex);
    }
    map['filter_query_json'] = Variable<String>(filterQueryJson);
    map['sort_order'] = Variable<int>(sortOrder);
    map['is_deleted'] = Variable<int>(isDeleted);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SmartFoldersCompanion toCompanion(bool nullToAbsent) {
    return SmartFoldersCompanion(
      id: Value(id),
      workspaceId: Value(workspaceId),
      name: Value(name),
      icon: icon == null && nullToAbsent ? const Value.absent() : Value(icon),
      colorHex: colorHex == null && nullToAbsent
          ? const Value.absent()
          : Value(colorHex),
      filterQueryJson: Value(filterQueryJson),
      sortOrder: Value(sortOrder),
      isDeleted: Value(isDeleted),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
      updatedAt: Value(updatedAt),
    );
  }

  factory SmartFolder.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SmartFolder(
      id: serializer.fromJson<String>(json['id']),
      workspaceId: serializer.fromJson<String>(json['workspaceId']),
      name: serializer.fromJson<String>(json['name']),
      icon: serializer.fromJson<String?>(json['icon']),
      colorHex: serializer.fromJson<String?>(json['colorHex']),
      filterQueryJson: serializer.fromJson<String>(json['filterQueryJson']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'workspaceId': serializer.toJson<String>(workspaceId),
      'name': serializer.toJson<String>(name),
      'icon': serializer.toJson<String?>(icon),
      'colorHex': serializer.toJson<String?>(colorHex),
      'filterQueryJson': serializer.toJson<String>(filterQueryJson),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  SmartFolder copyWith({
    String? id,
    String? workspaceId,
    String? name,
    Value<String?> icon = const Value.absent(),
    Value<String?> colorHex = const Value.absent(),
    String? filterQueryJson,
    int? sortOrder,
    int? isDeleted,
    String? hlcUpdatedAt,
    String? originDeviceId,
    int? updatedAt,
  }) => SmartFolder(
    id: id ?? this.id,
    workspaceId: workspaceId ?? this.workspaceId,
    name: name ?? this.name,
    icon: icon.present ? icon.value : this.icon,
    colorHex: colorHex.present ? colorHex.value : this.colorHex,
    filterQueryJson: filterQueryJson ?? this.filterQueryJson,
    sortOrder: sortOrder ?? this.sortOrder,
    isDeleted: isDeleted ?? this.isDeleted,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  SmartFolder copyWithCompanion(SmartFoldersCompanion data) {
    return SmartFolder(
      id: data.id.present ? data.id.value : this.id,
      workspaceId: data.workspaceId.present
          ? data.workspaceId.value
          : this.workspaceId,
      name: data.name.present ? data.name.value : this.name,
      icon: data.icon.present ? data.icon.value : this.icon,
      colorHex: data.colorHex.present ? data.colorHex.value : this.colorHex,
      filterQueryJson: data.filterQueryJson.present
          ? data.filterQueryJson.value
          : this.filterQueryJson,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SmartFolder(')
          ..write('id: $id, ')
          ..write('workspaceId: $workspaceId, ')
          ..write('name: $name, ')
          ..write('icon: $icon, ')
          ..write('colorHex: $colorHex, ')
          ..write('filterQueryJson: $filterQueryJson, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    workspaceId,
    name,
    icon,
    colorHex,
    filterQueryJson,
    sortOrder,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SmartFolder &&
          other.id == this.id &&
          other.workspaceId == this.workspaceId &&
          other.name == this.name &&
          other.icon == this.icon &&
          other.colorHex == this.colorHex &&
          other.filterQueryJson == this.filterQueryJson &&
          other.sortOrder == this.sortOrder &&
          other.isDeleted == this.isDeleted &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId &&
          other.updatedAt == this.updatedAt);
}

class SmartFoldersCompanion extends UpdateCompanion<SmartFolder> {
  final Value<String> id;
  final Value<String> workspaceId;
  final Value<String> name;
  final Value<String?> icon;
  final Value<String?> colorHex;
  final Value<String> filterQueryJson;
  final Value<int> sortOrder;
  final Value<int> isDeleted;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SmartFoldersCompanion({
    this.id = const Value.absent(),
    this.workspaceId = const Value.absent(),
    this.name = const Value.absent(),
    this.icon = const Value.absent(),
    this.colorHex = const Value.absent(),
    this.filterQueryJson = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SmartFoldersCompanion.insert({
    required String id,
    required String workspaceId,
    required String name,
    this.icon = const Value.absent(),
    this.colorHex = const Value.absent(),
    required String filterQueryJson,
    this.sortOrder = const Value.absent(),
    this.isDeleted = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       workspaceId = Value(workspaceId),
       name = Value(name),
       filterQueryJson = Value(filterQueryJson),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId),
       updatedAt = Value(updatedAt);
  static Insertable<SmartFolder> custom({
    Expression<String>? id,
    Expression<String>? workspaceId,
    Expression<String>? name,
    Expression<String>? icon,
    Expression<String>? colorHex,
    Expression<String>? filterQueryJson,
    Expression<int>? sortOrder,
    Expression<int>? isDeleted,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (workspaceId != null) 'workspace_id': workspaceId,
      if (name != null) 'name': name,
      if (icon != null) 'icon': icon,
      if (colorHex != null) 'color_hex': colorHex,
      if (filterQueryJson != null) 'filter_query_json': filterQueryJson,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SmartFoldersCompanion copyWith({
    Value<String>? id,
    Value<String>? workspaceId,
    Value<String>? name,
    Value<String?>? icon,
    Value<String?>? colorHex,
    Value<String>? filterQueryJson,
    Value<int>? sortOrder,
    Value<int>? isDeleted,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return SmartFoldersCompanion(
      id: id ?? this.id,
      workspaceId: workspaceId ?? this.workspaceId,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      colorHex: colorHex ?? this.colorHex,
      filterQueryJson: filterQueryJson ?? this.filterQueryJson,
      sortOrder: sortOrder ?? this.sortOrder,
      isDeleted: isDeleted ?? this.isDeleted,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (workspaceId.present) {
      map['workspace_id'] = Variable<String>(workspaceId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (icon.present) {
      map['icon'] = Variable<String>(icon.value);
    }
    if (colorHex.present) {
      map['color_hex'] = Variable<String>(colorHex.value);
    }
    if (filterQueryJson.present) {
      map['filter_query_json'] = Variable<String>(filterQueryJson.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SmartFoldersCompanion(')
          ..write('id: $id, ')
          ..write('workspaceId: $workspaceId, ')
          ..write('name: $name, ')
          ..write('icon: $icon, ')
          ..write('colorHex: $colorHex, ')
          ..write('filterQueryJson: $filterQueryJson, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RoutingRulesTable extends RoutingRules
    with TableInfo<$RoutingRulesTable, RoutingRule> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RoutingRulesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _workspaceIdMeta = const VerificationMeta(
    'workspaceId',
  );
  @override
  late final GeneratedColumn<String> workspaceId = GeneratedColumn<String>(
    'workspace_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES workspaces (id)',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _priorityMeta = const VerificationMeta(
    'priority',
  );
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
    'priority',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(100),
  );
  static const VerificationMeta _isEnabledMeta = const VerificationMeta(
    'isEnabled',
  );
  @override
  late final GeneratedColumn<int> isEnabled = GeneratedColumn<int>(
    'is_enabled',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _conditionsJsonMeta = const VerificationMeta(
    'conditionsJson',
  );
  @override
  late final GeneratedColumn<String> conditionsJson = GeneratedColumn<String>(
    'conditions_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetFolderIdMeta = const VerificationMeta(
    'targetFolderId',
  );
  @override
  late final GeneratedColumn<String> targetFolderId = GeneratedColumn<String>(
    'target_folder_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES archive_folders (id)',
    ),
  );
  static const VerificationMeta _targetPathTemplateMeta =
      const VerificationMeta('targetPathTemplate');
  @override
  late final GeneratedColumn<String> targetPathTemplate =
      GeneratedColumn<String>(
        'target_path_template',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _actionsJsonMeta = const VerificationMeta(
    'actionsJson',
  );
  @override
  late final GeneratedColumn<String> actionsJson = GeneratedColumn<String>(
    'actions_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _minConfidenceMeta = const VerificationMeta(
    'minConfidence',
  );
  @override
  late final GeneratedColumn<double> minConfidence = GeneratedColumn<double>(
    'min_confidence',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0.8),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    workspaceId,
    name,
    priority,
    isEnabled,
    conditionsJson,
    targetFolderId,
    targetPathTemplate,
    actionsJson,
    minConfidence,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'routing_rules';
  @override
  VerificationContext validateIntegrity(
    Insertable<RoutingRule> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('workspace_id')) {
      context.handle(
        _workspaceIdMeta,
        workspaceId.isAcceptableOrUnknown(
          data['workspace_id']!,
          _workspaceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_workspaceIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('priority')) {
      context.handle(
        _priorityMeta,
        priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta),
      );
    }
    if (data.containsKey('is_enabled')) {
      context.handle(
        _isEnabledMeta,
        isEnabled.isAcceptableOrUnknown(data['is_enabled']!, _isEnabledMeta),
      );
    }
    if (data.containsKey('conditions_json')) {
      context.handle(
        _conditionsJsonMeta,
        conditionsJson.isAcceptableOrUnknown(
          data['conditions_json']!,
          _conditionsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_conditionsJsonMeta);
    }
    if (data.containsKey('target_folder_id')) {
      context.handle(
        _targetFolderIdMeta,
        targetFolderId.isAcceptableOrUnknown(
          data['target_folder_id']!,
          _targetFolderIdMeta,
        ),
      );
    }
    if (data.containsKey('target_path_template')) {
      context.handle(
        _targetPathTemplateMeta,
        targetPathTemplate.isAcceptableOrUnknown(
          data['target_path_template']!,
          _targetPathTemplateMeta,
        ),
      );
    }
    if (data.containsKey('actions_json')) {
      context.handle(
        _actionsJsonMeta,
        actionsJson.isAcceptableOrUnknown(
          data['actions_json']!,
          _actionsJsonMeta,
        ),
      );
    }
    if (data.containsKey('min_confidence')) {
      context.handle(
        _minConfidenceMeta,
        minConfidence.isAcceptableOrUnknown(
          data['min_confidence']!,
          _minConfidenceMeta,
        ),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  RoutingRule map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RoutingRule(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      workspaceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}workspace_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      priority: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}priority'],
      )!,
      isEnabled: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_enabled'],
      )!,
      conditionsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conditions_json'],
      )!,
      targetFolderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_folder_id'],
      ),
      targetPathTemplate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_path_template'],
      ),
      actionsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}actions_json'],
      ),
      minConfidence: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}min_confidence'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
    );
  }

  @override
  $RoutingRulesTable createAlias(String alias) {
    return $RoutingRulesTable(attachedDatabase, alias);
  }
}

class RoutingRule extends DataClass implements Insertable<RoutingRule> {
  final String id;
  final String workspaceId;
  final String name;
  final int priority;
  final int isEnabled;
  final String conditionsJson;
  final String? targetFolderId;
  final String? targetPathTemplate;
  final String? actionsJson;
  final double minConfidence;
  final int isDeleted;
  final String hlcUpdatedAt;
  final String originDeviceId;
  const RoutingRule({
    required this.id,
    required this.workspaceId,
    required this.name,
    required this.priority,
    required this.isEnabled,
    required this.conditionsJson,
    this.targetFolderId,
    this.targetPathTemplate,
    this.actionsJson,
    required this.minConfidence,
    required this.isDeleted,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['workspace_id'] = Variable<String>(workspaceId);
    map['name'] = Variable<String>(name);
    map['priority'] = Variable<int>(priority);
    map['is_enabled'] = Variable<int>(isEnabled);
    map['conditions_json'] = Variable<String>(conditionsJson);
    if (!nullToAbsent || targetFolderId != null) {
      map['target_folder_id'] = Variable<String>(targetFolderId);
    }
    if (!nullToAbsent || targetPathTemplate != null) {
      map['target_path_template'] = Variable<String>(targetPathTemplate);
    }
    if (!nullToAbsent || actionsJson != null) {
      map['actions_json'] = Variable<String>(actionsJson);
    }
    map['min_confidence'] = Variable<double>(minConfidence);
    map['is_deleted'] = Variable<int>(isDeleted);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    return map;
  }

  RoutingRulesCompanion toCompanion(bool nullToAbsent) {
    return RoutingRulesCompanion(
      id: Value(id),
      workspaceId: Value(workspaceId),
      name: Value(name),
      priority: Value(priority),
      isEnabled: Value(isEnabled),
      conditionsJson: Value(conditionsJson),
      targetFolderId: targetFolderId == null && nullToAbsent
          ? const Value.absent()
          : Value(targetFolderId),
      targetPathTemplate: targetPathTemplate == null && nullToAbsent
          ? const Value.absent()
          : Value(targetPathTemplate),
      actionsJson: actionsJson == null && nullToAbsent
          ? const Value.absent()
          : Value(actionsJson),
      minConfidence: Value(minConfidence),
      isDeleted: Value(isDeleted),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
    );
  }

  factory RoutingRule.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RoutingRule(
      id: serializer.fromJson<String>(json['id']),
      workspaceId: serializer.fromJson<String>(json['workspaceId']),
      name: serializer.fromJson<String>(json['name']),
      priority: serializer.fromJson<int>(json['priority']),
      isEnabled: serializer.fromJson<int>(json['isEnabled']),
      conditionsJson: serializer.fromJson<String>(json['conditionsJson']),
      targetFolderId: serializer.fromJson<String?>(json['targetFolderId']),
      targetPathTemplate: serializer.fromJson<String?>(
        json['targetPathTemplate'],
      ),
      actionsJson: serializer.fromJson<String?>(json['actionsJson']),
      minConfidence: serializer.fromJson<double>(json['minConfidence']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'workspaceId': serializer.toJson<String>(workspaceId),
      'name': serializer.toJson<String>(name),
      'priority': serializer.toJson<int>(priority),
      'isEnabled': serializer.toJson<int>(isEnabled),
      'conditionsJson': serializer.toJson<String>(conditionsJson),
      'targetFolderId': serializer.toJson<String?>(targetFolderId),
      'targetPathTemplate': serializer.toJson<String?>(targetPathTemplate),
      'actionsJson': serializer.toJson<String?>(actionsJson),
      'minConfidence': serializer.toJson<double>(minConfidence),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
    };
  }

  RoutingRule copyWith({
    String? id,
    String? workspaceId,
    String? name,
    int? priority,
    int? isEnabled,
    String? conditionsJson,
    Value<String?> targetFolderId = const Value.absent(),
    Value<String?> targetPathTemplate = const Value.absent(),
    Value<String?> actionsJson = const Value.absent(),
    double? minConfidence,
    int? isDeleted,
    String? hlcUpdatedAt,
    String? originDeviceId,
  }) => RoutingRule(
    id: id ?? this.id,
    workspaceId: workspaceId ?? this.workspaceId,
    name: name ?? this.name,
    priority: priority ?? this.priority,
    isEnabled: isEnabled ?? this.isEnabled,
    conditionsJson: conditionsJson ?? this.conditionsJson,
    targetFolderId: targetFolderId.present
        ? targetFolderId.value
        : this.targetFolderId,
    targetPathTemplate: targetPathTemplate.present
        ? targetPathTemplate.value
        : this.targetPathTemplate,
    actionsJson: actionsJson.present ? actionsJson.value : this.actionsJson,
    minConfidence: minConfidence ?? this.minConfidence,
    isDeleted: isDeleted ?? this.isDeleted,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
  );
  RoutingRule copyWithCompanion(RoutingRulesCompanion data) {
    return RoutingRule(
      id: data.id.present ? data.id.value : this.id,
      workspaceId: data.workspaceId.present
          ? data.workspaceId.value
          : this.workspaceId,
      name: data.name.present ? data.name.value : this.name,
      priority: data.priority.present ? data.priority.value : this.priority,
      isEnabled: data.isEnabled.present ? data.isEnabled.value : this.isEnabled,
      conditionsJson: data.conditionsJson.present
          ? data.conditionsJson.value
          : this.conditionsJson,
      targetFolderId: data.targetFolderId.present
          ? data.targetFolderId.value
          : this.targetFolderId,
      targetPathTemplate: data.targetPathTemplate.present
          ? data.targetPathTemplate.value
          : this.targetPathTemplate,
      actionsJson: data.actionsJson.present
          ? data.actionsJson.value
          : this.actionsJson,
      minConfidence: data.minConfidence.present
          ? data.minConfidence.value
          : this.minConfidence,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RoutingRule(')
          ..write('id: $id, ')
          ..write('workspaceId: $workspaceId, ')
          ..write('name: $name, ')
          ..write('priority: $priority, ')
          ..write('isEnabled: $isEnabled, ')
          ..write('conditionsJson: $conditionsJson, ')
          ..write('targetFolderId: $targetFolderId, ')
          ..write('targetPathTemplate: $targetPathTemplate, ')
          ..write('actionsJson: $actionsJson, ')
          ..write('minConfidence: $minConfidence, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    workspaceId,
    name,
    priority,
    isEnabled,
    conditionsJson,
    targetFolderId,
    targetPathTemplate,
    actionsJson,
    minConfidence,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RoutingRule &&
          other.id == this.id &&
          other.workspaceId == this.workspaceId &&
          other.name == this.name &&
          other.priority == this.priority &&
          other.isEnabled == this.isEnabled &&
          other.conditionsJson == this.conditionsJson &&
          other.targetFolderId == this.targetFolderId &&
          other.targetPathTemplate == this.targetPathTemplate &&
          other.actionsJson == this.actionsJson &&
          other.minConfidence == this.minConfidence &&
          other.isDeleted == this.isDeleted &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId);
}

class RoutingRulesCompanion extends UpdateCompanion<RoutingRule> {
  final Value<String> id;
  final Value<String> workspaceId;
  final Value<String> name;
  final Value<int> priority;
  final Value<int> isEnabled;
  final Value<String> conditionsJson;
  final Value<String?> targetFolderId;
  final Value<String?> targetPathTemplate;
  final Value<String?> actionsJson;
  final Value<double> minConfidence;
  final Value<int> isDeleted;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> rowid;
  const RoutingRulesCompanion({
    this.id = const Value.absent(),
    this.workspaceId = const Value.absent(),
    this.name = const Value.absent(),
    this.priority = const Value.absent(),
    this.isEnabled = const Value.absent(),
    this.conditionsJson = const Value.absent(),
    this.targetFolderId = const Value.absent(),
    this.targetPathTemplate = const Value.absent(),
    this.actionsJson = const Value.absent(),
    this.minConfidence = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RoutingRulesCompanion.insert({
    required String id,
    required String workspaceId,
    required String name,
    this.priority = const Value.absent(),
    this.isEnabled = const Value.absent(),
    required String conditionsJson,
    this.targetFolderId = const Value.absent(),
    this.targetPathTemplate = const Value.absent(),
    this.actionsJson = const Value.absent(),
    this.minConfidence = const Value.absent(),
    this.isDeleted = const Value.absent(),
    required String hlcUpdatedAt,
    required String originDeviceId,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       workspaceId = Value(workspaceId),
       name = Value(name),
       conditionsJson = Value(conditionsJson),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId);
  static Insertable<RoutingRule> custom({
    Expression<String>? id,
    Expression<String>? workspaceId,
    Expression<String>? name,
    Expression<int>? priority,
    Expression<int>? isEnabled,
    Expression<String>? conditionsJson,
    Expression<String>? targetFolderId,
    Expression<String>? targetPathTemplate,
    Expression<String>? actionsJson,
    Expression<double>? minConfidence,
    Expression<int>? isDeleted,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (workspaceId != null) 'workspace_id': workspaceId,
      if (name != null) 'name': name,
      if (priority != null) 'priority': priority,
      if (isEnabled != null) 'is_enabled': isEnabled,
      if (conditionsJson != null) 'conditions_json': conditionsJson,
      if (targetFolderId != null) 'target_folder_id': targetFolderId,
      if (targetPathTemplate != null)
        'target_path_template': targetPathTemplate,
      if (actionsJson != null) 'actions_json': actionsJson,
      if (minConfidence != null) 'min_confidence': minConfidence,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RoutingRulesCompanion copyWith({
    Value<String>? id,
    Value<String>? workspaceId,
    Value<String>? name,
    Value<int>? priority,
    Value<int>? isEnabled,
    Value<String>? conditionsJson,
    Value<String?>? targetFolderId,
    Value<String?>? targetPathTemplate,
    Value<String?>? actionsJson,
    Value<double>? minConfidence,
    Value<int>? isDeleted,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? rowid,
  }) {
    return RoutingRulesCompanion(
      id: id ?? this.id,
      workspaceId: workspaceId ?? this.workspaceId,
      name: name ?? this.name,
      priority: priority ?? this.priority,
      isEnabled: isEnabled ?? this.isEnabled,
      conditionsJson: conditionsJson ?? this.conditionsJson,
      targetFolderId: targetFolderId ?? this.targetFolderId,
      targetPathTemplate: targetPathTemplate ?? this.targetPathTemplate,
      actionsJson: actionsJson ?? this.actionsJson,
      minConfidence: minConfidence ?? this.minConfidence,
      isDeleted: isDeleted ?? this.isDeleted,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (workspaceId.present) {
      map['workspace_id'] = Variable<String>(workspaceId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (isEnabled.present) {
      map['is_enabled'] = Variable<int>(isEnabled.value);
    }
    if (conditionsJson.present) {
      map['conditions_json'] = Variable<String>(conditionsJson.value);
    }
    if (targetFolderId.present) {
      map['target_folder_id'] = Variable<String>(targetFolderId.value);
    }
    if (targetPathTemplate.present) {
      map['target_path_template'] = Variable<String>(targetPathTemplate.value);
    }
    if (actionsJson.present) {
      map['actions_json'] = Variable<String>(actionsJson.value);
    }
    if (minConfidence.present) {
      map['min_confidence'] = Variable<double>(minConfidence.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RoutingRulesCompanion(')
          ..write('id: $id, ')
          ..write('workspaceId: $workspaceId, ')
          ..write('name: $name, ')
          ..write('priority: $priority, ')
          ..write('isEnabled: $isEnabled, ')
          ..write('conditionsJson: $conditionsJson, ')
          ..write('targetFolderId: $targetFolderId, ')
          ..write('targetPathTemplate: $targetPathTemplate, ')
          ..write('actionsJson: $actionsJson, ')
          ..write('minConfidence: $minConfidence, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FolderClassifierTermsTable extends FolderClassifierTerms
    with TableInfo<$FolderClassifierTermsTable, FolderClassifierTerm> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FolderClassifierTermsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _folderIdMeta = const VerificationMeta(
    'folderId',
  );
  @override
  late final GeneratedColumn<String> folderId = GeneratedColumn<String>(
    'folder_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES archive_folders (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _termMeta = const VerificationMeta('term');
  @override
  late final GeneratedColumn<String> term = GeneratedColumn<String>(
    'term',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _manualWeightMeta = const VerificationMeta(
    'manualWeight',
  );
  @override
  late final GeneratedColumn<double> manualWeight = GeneratedColumn<double>(
    'manual_weight',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _learnedCountMeta = const VerificationMeta(
    'learnedCount',
  );
  @override
  late final GeneratedColumn<int> learnedCount = GeneratedColumn<int>(
    'learned_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    folderId,
    term,
    manualWeight,
    learnedCount,
    updatedAt,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'folder_classifier_terms';
  @override
  VerificationContext validateIntegrity(
    Insertable<FolderClassifierTerm> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('folder_id')) {
      context.handle(
        _folderIdMeta,
        folderId.isAcceptableOrUnknown(data['folder_id']!, _folderIdMeta),
      );
    } else if (isInserting) {
      context.missing(_folderIdMeta);
    }
    if (data.containsKey('term')) {
      context.handle(
        _termMeta,
        term.isAcceptableOrUnknown(data['term']!, _termMeta),
      );
    } else if (isInserting) {
      context.missing(_termMeta);
    }
    if (data.containsKey('manual_weight')) {
      context.handle(
        _manualWeightMeta,
        manualWeight.isAcceptableOrUnknown(
          data['manual_weight']!,
          _manualWeightMeta,
        ),
      );
    }
    if (data.containsKey('learned_count')) {
      context.handle(
        _learnedCountMeta,
        learnedCount.isAcceptableOrUnknown(
          data['learned_count']!,
          _learnedCountMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {folderId, term};
  @override
  FolderClassifierTerm map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FolderClassifierTerm(
      folderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}folder_id'],
      )!,
      term: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}term'],
      )!,
      manualWeight: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}manual_weight'],
      )!,
      learnedCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}learned_count'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
    );
  }

  @override
  $FolderClassifierTermsTable createAlias(String alias) {
    return $FolderClassifierTermsTable(attachedDatabase, alias);
  }
}

class FolderClassifierTerm extends DataClass
    implements Insertable<FolderClassifierTerm> {
  final String folderId;
  final String term;
  final double manualWeight;
  final int learnedCount;
  final int updatedAt;
  final int isDeleted;
  final String hlcUpdatedAt;
  final String originDeviceId;
  const FolderClassifierTerm({
    required this.folderId,
    required this.term,
    required this.manualWeight,
    required this.learnedCount,
    required this.updatedAt,
    required this.isDeleted,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['folder_id'] = Variable<String>(folderId);
    map['term'] = Variable<String>(term);
    map['manual_weight'] = Variable<double>(manualWeight);
    map['learned_count'] = Variable<int>(learnedCount);
    map['updated_at'] = Variable<int>(updatedAt);
    map['is_deleted'] = Variable<int>(isDeleted);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    return map;
  }

  FolderClassifierTermsCompanion toCompanion(bool nullToAbsent) {
    return FolderClassifierTermsCompanion(
      folderId: Value(folderId),
      term: Value(term),
      manualWeight: Value(manualWeight),
      learnedCount: Value(learnedCount),
      updatedAt: Value(updatedAt),
      isDeleted: Value(isDeleted),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
    );
  }

  factory FolderClassifierTerm.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FolderClassifierTerm(
      folderId: serializer.fromJson<String>(json['folderId']),
      term: serializer.fromJson<String>(json['term']),
      manualWeight: serializer.fromJson<double>(json['manualWeight']),
      learnedCount: serializer.fromJson<int>(json['learnedCount']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'folderId': serializer.toJson<String>(folderId),
      'term': serializer.toJson<String>(term),
      'manualWeight': serializer.toJson<double>(manualWeight),
      'learnedCount': serializer.toJson<int>(learnedCount),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
    };
  }

  FolderClassifierTerm copyWith({
    String? folderId,
    String? term,
    double? manualWeight,
    int? learnedCount,
    int? updatedAt,
    int? isDeleted,
    String? hlcUpdatedAt,
    String? originDeviceId,
  }) => FolderClassifierTerm(
    folderId: folderId ?? this.folderId,
    term: term ?? this.term,
    manualWeight: manualWeight ?? this.manualWeight,
    learnedCount: learnedCount ?? this.learnedCount,
    updatedAt: updatedAt ?? this.updatedAt,
    isDeleted: isDeleted ?? this.isDeleted,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
  );
  FolderClassifierTerm copyWithCompanion(FolderClassifierTermsCompanion data) {
    return FolderClassifierTerm(
      folderId: data.folderId.present ? data.folderId.value : this.folderId,
      term: data.term.present ? data.term.value : this.term,
      manualWeight: data.manualWeight.present
          ? data.manualWeight.value
          : this.manualWeight,
      learnedCount: data.learnedCount.present
          ? data.learnedCount.value
          : this.learnedCount,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FolderClassifierTerm(')
          ..write('folderId: $folderId, ')
          ..write('term: $term, ')
          ..write('manualWeight: $manualWeight, ')
          ..write('learnedCount: $learnedCount, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    folderId,
    term,
    manualWeight,
    learnedCount,
    updatedAt,
    isDeleted,
    hlcUpdatedAt,
    originDeviceId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FolderClassifierTerm &&
          other.folderId == this.folderId &&
          other.term == this.term &&
          other.manualWeight == this.manualWeight &&
          other.learnedCount == this.learnedCount &&
          other.updatedAt == this.updatedAt &&
          other.isDeleted == this.isDeleted &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId);
}

class FolderClassifierTermsCompanion
    extends UpdateCompanion<FolderClassifierTerm> {
  final Value<String> folderId;
  final Value<String> term;
  final Value<double> manualWeight;
  final Value<int> learnedCount;
  final Value<int> updatedAt;
  final Value<int> isDeleted;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> rowid;
  const FolderClassifierTermsCompanion({
    this.folderId = const Value.absent(),
    this.term = const Value.absent(),
    this.manualWeight = const Value.absent(),
    this.learnedCount = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FolderClassifierTermsCompanion.insert({
    required String folderId,
    required String term,
    this.manualWeight = const Value.absent(),
    this.learnedCount = const Value.absent(),
    required int updatedAt,
    this.isDeleted = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : folderId = Value(folderId),
       term = Value(term),
       updatedAt = Value(updatedAt);
  static Insertable<FolderClassifierTerm> custom({
    Expression<String>? folderId,
    Expression<String>? term,
    Expression<double>? manualWeight,
    Expression<int>? learnedCount,
    Expression<int>? updatedAt,
    Expression<int>? isDeleted,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (folderId != null) 'folder_id': folderId,
      if (term != null) 'term': term,
      if (manualWeight != null) 'manual_weight': manualWeight,
      if (learnedCount != null) 'learned_count': learnedCount,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FolderClassifierTermsCompanion copyWith({
    Value<String>? folderId,
    Value<String>? term,
    Value<double>? manualWeight,
    Value<int>? learnedCount,
    Value<int>? updatedAt,
    Value<int>? isDeleted,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? rowid,
  }) {
    return FolderClassifierTermsCompanion(
      folderId: folderId ?? this.folderId,
      term: term ?? this.term,
      manualWeight: manualWeight ?? this.manualWeight,
      learnedCount: learnedCount ?? this.learnedCount,
      updatedAt: updatedAt ?? this.updatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (folderId.present) {
      map['folder_id'] = Variable<String>(folderId.value);
    }
    if (term.present) {
      map['term'] = Variable<String>(term.value);
    }
    if (manualWeight.present) {
      map['manual_weight'] = Variable<double>(manualWeight.value);
    }
    if (learnedCount.present) {
      map['learned_count'] = Variable<int>(learnedCount.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FolderClassifierTermsCompanion(')
          ..write('folderId: $folderId, ')
          ..write('term: $term, ')
          ..write('manualWeight: $manualWeight, ')
          ..write('learnedCount: $learnedCount, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RoutingBatchesTable extends RoutingBatches
    with TableInfo<$RoutingBatchesTable, RoutingBatch> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RoutingBatchesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _movesJsonMeta = const VerificationMeta(
    'movesJson',
  );
  @override
  late final GeneratedColumn<String> movesJson = GeneratedColumn<String>(
    'moves_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isRevertedMeta = const VerificationMeta(
    'isReverted',
  );
  @override
  late final GeneratedColumn<int> isReverted = GeneratedColumn<int>(
    'is_reverted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hlcUpdatedAtMeta = const VerificationMeta(
    'hlcUpdatedAt',
  );
  @override
  late final GeneratedColumn<String> hlcUpdatedAt = GeneratedColumn<String>(
    'hlc_updated_at',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originDeviceIdMeta = const VerificationMeta(
    'originDeviceId',
  );
  @override
  late final GeneratedColumn<String> originDeviceId = GeneratedColumn<String>(
    'origin_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    description,
    movesJson,
    isReverted,
    isDeleted,
    createdAt,
    hlcUpdatedAt,
    originDeviceId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'routing_batches';
  @override
  VerificationContext validateIntegrity(
    Insertable<RoutingBatch> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_descriptionMeta);
    }
    if (data.containsKey('moves_json')) {
      context.handle(
        _movesJsonMeta,
        movesJson.isAcceptableOrUnknown(data['moves_json']!, _movesJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_movesJsonMeta);
    }
    if (data.containsKey('is_reverted')) {
      context.handle(
        _isRevertedMeta,
        isReverted.isAcceptableOrUnknown(data['is_reverted']!, _isRevertedMeta),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('hlc_updated_at')) {
      context.handle(
        _hlcUpdatedAtMeta,
        hlcUpdatedAt.isAcceptableOrUnknown(
          data['hlc_updated_at']!,
          _hlcUpdatedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_hlcUpdatedAtMeta);
    }
    if (data.containsKey('origin_device_id')) {
      context.handle(
        _originDeviceIdMeta,
        originDeviceId.isAcceptableOrUnknown(
          data['origin_device_id']!,
          _originDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originDeviceIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  RoutingBatch map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RoutingBatch(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      movesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}moves_json'],
      )!,
      isReverted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_reverted'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      hlcUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hlc_updated_at'],
      )!,
      originDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin_device_id'],
      )!,
    );
  }

  @override
  $RoutingBatchesTable createAlias(String alias) {
    return $RoutingBatchesTable(attachedDatabase, alias);
  }
}

class RoutingBatch extends DataClass implements Insertable<RoutingBatch> {
  final String id;
  final String description;
  final String movesJson;
  final int isReverted;
  final int isDeleted;
  final int createdAt;
  final String hlcUpdatedAt;
  final String originDeviceId;
  const RoutingBatch({
    required this.id,
    required this.description,
    required this.movesJson,
    required this.isReverted,
    required this.isDeleted,
    required this.createdAt,
    required this.hlcUpdatedAt,
    required this.originDeviceId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['description'] = Variable<String>(description);
    map['moves_json'] = Variable<String>(movesJson);
    map['is_reverted'] = Variable<int>(isReverted);
    map['is_deleted'] = Variable<int>(isDeleted);
    map['created_at'] = Variable<int>(createdAt);
    map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt);
    map['origin_device_id'] = Variable<String>(originDeviceId);
    return map;
  }

  RoutingBatchesCompanion toCompanion(bool nullToAbsent) {
    return RoutingBatchesCompanion(
      id: Value(id),
      description: Value(description),
      movesJson: Value(movesJson),
      isReverted: Value(isReverted),
      isDeleted: Value(isDeleted),
      createdAt: Value(createdAt),
      hlcUpdatedAt: Value(hlcUpdatedAt),
      originDeviceId: Value(originDeviceId),
    );
  }

  factory RoutingBatch.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RoutingBatch(
      id: serializer.fromJson<String>(json['id']),
      description: serializer.fromJson<String>(json['description']),
      movesJson: serializer.fromJson<String>(json['movesJson']),
      isReverted: serializer.fromJson<int>(json['isReverted']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      hlcUpdatedAt: serializer.fromJson<String>(json['hlcUpdatedAt']),
      originDeviceId: serializer.fromJson<String>(json['originDeviceId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'description': serializer.toJson<String>(description),
      'movesJson': serializer.toJson<String>(movesJson),
      'isReverted': serializer.toJson<int>(isReverted),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'createdAt': serializer.toJson<int>(createdAt),
      'hlcUpdatedAt': serializer.toJson<String>(hlcUpdatedAt),
      'originDeviceId': serializer.toJson<String>(originDeviceId),
    };
  }

  RoutingBatch copyWith({
    String? id,
    String? description,
    String? movesJson,
    int? isReverted,
    int? isDeleted,
    int? createdAt,
    String? hlcUpdatedAt,
    String? originDeviceId,
  }) => RoutingBatch(
    id: id ?? this.id,
    description: description ?? this.description,
    movesJson: movesJson ?? this.movesJson,
    isReverted: isReverted ?? this.isReverted,
    isDeleted: isDeleted ?? this.isDeleted,
    createdAt: createdAt ?? this.createdAt,
    hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
    originDeviceId: originDeviceId ?? this.originDeviceId,
  );
  RoutingBatch copyWithCompanion(RoutingBatchesCompanion data) {
    return RoutingBatch(
      id: data.id.present ? data.id.value : this.id,
      description: data.description.present
          ? data.description.value
          : this.description,
      movesJson: data.movesJson.present ? data.movesJson.value : this.movesJson,
      isReverted: data.isReverted.present
          ? data.isReverted.value
          : this.isReverted,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      hlcUpdatedAt: data.hlcUpdatedAt.present
          ? data.hlcUpdatedAt.value
          : this.hlcUpdatedAt,
      originDeviceId: data.originDeviceId.present
          ? data.originDeviceId.value
          : this.originDeviceId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RoutingBatch(')
          ..write('id: $id, ')
          ..write('description: $description, ')
          ..write('movesJson: $movesJson, ')
          ..write('isReverted: $isReverted, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('createdAt: $createdAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    description,
    movesJson,
    isReverted,
    isDeleted,
    createdAt,
    hlcUpdatedAt,
    originDeviceId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RoutingBatch &&
          other.id == this.id &&
          other.description == this.description &&
          other.movesJson == this.movesJson &&
          other.isReverted == this.isReverted &&
          other.isDeleted == this.isDeleted &&
          other.createdAt == this.createdAt &&
          other.hlcUpdatedAt == this.hlcUpdatedAt &&
          other.originDeviceId == this.originDeviceId);
}

class RoutingBatchesCompanion extends UpdateCompanion<RoutingBatch> {
  final Value<String> id;
  final Value<String> description;
  final Value<String> movesJson;
  final Value<int> isReverted;
  final Value<int> isDeleted;
  final Value<int> createdAt;
  final Value<String> hlcUpdatedAt;
  final Value<String> originDeviceId;
  final Value<int> rowid;
  const RoutingBatchesCompanion({
    this.id = const Value.absent(),
    this.description = const Value.absent(),
    this.movesJson = const Value.absent(),
    this.isReverted = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.hlcUpdatedAt = const Value.absent(),
    this.originDeviceId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RoutingBatchesCompanion.insert({
    required String id,
    required String description,
    required String movesJson,
    this.isReverted = const Value.absent(),
    this.isDeleted = const Value.absent(),
    required int createdAt,
    required String hlcUpdatedAt,
    required String originDeviceId,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       description = Value(description),
       movesJson = Value(movesJson),
       createdAt = Value(createdAt),
       hlcUpdatedAt = Value(hlcUpdatedAt),
       originDeviceId = Value(originDeviceId);
  static Insertable<RoutingBatch> custom({
    Expression<String>? id,
    Expression<String>? description,
    Expression<String>? movesJson,
    Expression<int>? isReverted,
    Expression<int>? isDeleted,
    Expression<int>? createdAt,
    Expression<String>? hlcUpdatedAt,
    Expression<String>? originDeviceId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (description != null) 'description': description,
      if (movesJson != null) 'moves_json': movesJson,
      if (isReverted != null) 'is_reverted': isReverted,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (createdAt != null) 'created_at': createdAt,
      if (hlcUpdatedAt != null) 'hlc_updated_at': hlcUpdatedAt,
      if (originDeviceId != null) 'origin_device_id': originDeviceId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RoutingBatchesCompanion copyWith({
    Value<String>? id,
    Value<String>? description,
    Value<String>? movesJson,
    Value<int>? isReverted,
    Value<int>? isDeleted,
    Value<int>? createdAt,
    Value<String>? hlcUpdatedAt,
    Value<String>? originDeviceId,
    Value<int>? rowid,
  }) {
    return RoutingBatchesCompanion(
      id: id ?? this.id,
      description: description ?? this.description,
      movesJson: movesJson ?? this.movesJson,
      isReverted: isReverted ?? this.isReverted,
      isDeleted: isDeleted ?? this.isDeleted,
      createdAt: createdAt ?? this.createdAt,
      hlcUpdatedAt: hlcUpdatedAt ?? this.hlcUpdatedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (movesJson.present) {
      map['moves_json'] = Variable<String>(movesJson.value);
    }
    if (isReverted.present) {
      map['is_reverted'] = Variable<int>(isReverted.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (hlcUpdatedAt.present) {
      map['hlc_updated_at'] = Variable<String>(hlcUpdatedAt.value);
    }
    if (originDeviceId.present) {
      map['origin_device_id'] = Variable<String>(originDeviceId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RoutingBatchesCompanion(')
          ..write('id: $id, ')
          ..write('description: $description, ')
          ..write('movesJson: $movesJson, ')
          ..write('isReverted: $isReverted, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('createdAt: $createdAt, ')
          ..write('hlcUpdatedAt: $hlcUpdatedAt, ')
          ..write('originDeviceId: $originDeviceId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $WebSessionsTable extends WebSessions
    with TableInfo<$WebSessionsTable, WebSession> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WebSessionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastSeenAtMeta = const VerificationMeta(
    'lastSeenAt',
  );
  @override
  late final GeneratedColumn<int> lastSeenAt = GeneratedColumn<int>(
    'last_seen_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _clientIpMeta = const VerificationMeta(
    'clientIp',
  );
  @override
  late final GeneratedColumn<String> clientIp = GeneratedColumn<String>(
    'client_ip',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _userAgentMeta = const VerificationMeta(
    'userAgent',
  );
  @override
  late final GeneratedColumn<String> userAgent = GeneratedColumn<String>(
    'user_agent',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _isRevokedMeta = const VerificationMeta(
    'isRevoked',
  );
  @override
  late final GeneratedColumn<int> isRevoked = GeneratedColumn<int>(
    'is_revoked',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    createdAt,
    lastSeenAt,
    clientIp,
    userAgent,
    isRevoked,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'web_sessions';
  @override
  VerificationContext validateIntegrity(
    Insertable<WebSession> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('last_seen_at')) {
      context.handle(
        _lastSeenAtMeta,
        lastSeenAt.isAcceptableOrUnknown(
          data['last_seen_at']!,
          _lastSeenAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastSeenAtMeta);
    }
    if (data.containsKey('client_ip')) {
      context.handle(
        _clientIpMeta,
        clientIp.isAcceptableOrUnknown(data['client_ip']!, _clientIpMeta),
      );
    }
    if (data.containsKey('user_agent')) {
      context.handle(
        _userAgentMeta,
        userAgent.isAcceptableOrUnknown(data['user_agent']!, _userAgentMeta),
      );
    }
    if (data.containsKey('is_revoked')) {
      context.handle(
        _isRevokedMeta,
        isRevoked.isAcceptableOrUnknown(data['is_revoked']!, _isRevokedMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  WebSession map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WebSession(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      lastSeenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_seen_at'],
      )!,
      clientIp: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_ip'],
      )!,
      userAgent: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_agent'],
      )!,
      isRevoked: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_revoked'],
      )!,
    );
  }

  @override
  $WebSessionsTable createAlias(String alias) {
    return $WebSessionsTable(attachedDatabase, alias);
  }
}

class WebSession extends DataClass implements Insertable<WebSession> {
  final String id;
  final int createdAt;
  final int lastSeenAt;
  final String clientIp;
  final String userAgent;
  final int isRevoked;
  const WebSession({
    required this.id,
    required this.createdAt,
    required this.lastSeenAt,
    required this.clientIp,
    required this.userAgent,
    required this.isRevoked,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['created_at'] = Variable<int>(createdAt);
    map['last_seen_at'] = Variable<int>(lastSeenAt);
    map['client_ip'] = Variable<String>(clientIp);
    map['user_agent'] = Variable<String>(userAgent);
    map['is_revoked'] = Variable<int>(isRevoked);
    return map;
  }

  WebSessionsCompanion toCompanion(bool nullToAbsent) {
    return WebSessionsCompanion(
      id: Value(id),
      createdAt: Value(createdAt),
      lastSeenAt: Value(lastSeenAt),
      clientIp: Value(clientIp),
      userAgent: Value(userAgent),
      isRevoked: Value(isRevoked),
    );
  }

  factory WebSession.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WebSession(
      id: serializer.fromJson<String>(json['id']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      lastSeenAt: serializer.fromJson<int>(json['lastSeenAt']),
      clientIp: serializer.fromJson<String>(json['clientIp']),
      userAgent: serializer.fromJson<String>(json['userAgent']),
      isRevoked: serializer.fromJson<int>(json['isRevoked']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'createdAt': serializer.toJson<int>(createdAt),
      'lastSeenAt': serializer.toJson<int>(lastSeenAt),
      'clientIp': serializer.toJson<String>(clientIp),
      'userAgent': serializer.toJson<String>(userAgent),
      'isRevoked': serializer.toJson<int>(isRevoked),
    };
  }

  WebSession copyWith({
    String? id,
    int? createdAt,
    int? lastSeenAt,
    String? clientIp,
    String? userAgent,
    int? isRevoked,
  }) => WebSession(
    id: id ?? this.id,
    createdAt: createdAt ?? this.createdAt,
    lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    clientIp: clientIp ?? this.clientIp,
    userAgent: userAgent ?? this.userAgent,
    isRevoked: isRevoked ?? this.isRevoked,
  );
  WebSession copyWithCompanion(WebSessionsCompanion data) {
    return WebSession(
      id: data.id.present ? data.id.value : this.id,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      lastSeenAt: data.lastSeenAt.present
          ? data.lastSeenAt.value
          : this.lastSeenAt,
      clientIp: data.clientIp.present ? data.clientIp.value : this.clientIp,
      userAgent: data.userAgent.present ? data.userAgent.value : this.userAgent,
      isRevoked: data.isRevoked.present ? data.isRevoked.value : this.isRevoked,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WebSession(')
          ..write('id: $id, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastSeenAt: $lastSeenAt, ')
          ..write('clientIp: $clientIp, ')
          ..write('userAgent: $userAgent, ')
          ..write('isRevoked: $isRevoked')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, createdAt, lastSeenAt, clientIp, userAgent, isRevoked);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WebSession &&
          other.id == this.id &&
          other.createdAt == this.createdAt &&
          other.lastSeenAt == this.lastSeenAt &&
          other.clientIp == this.clientIp &&
          other.userAgent == this.userAgent &&
          other.isRevoked == this.isRevoked);
}

class WebSessionsCompanion extends UpdateCompanion<WebSession> {
  final Value<String> id;
  final Value<int> createdAt;
  final Value<int> lastSeenAt;
  final Value<String> clientIp;
  final Value<String> userAgent;
  final Value<int> isRevoked;
  final Value<int> rowid;
  const WebSessionsCompanion({
    this.id = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.lastSeenAt = const Value.absent(),
    this.clientIp = const Value.absent(),
    this.userAgent = const Value.absent(),
    this.isRevoked = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WebSessionsCompanion.insert({
    required String id,
    required int createdAt,
    required int lastSeenAt,
    this.clientIp = const Value.absent(),
    this.userAgent = const Value.absent(),
    this.isRevoked = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       createdAt = Value(createdAt),
       lastSeenAt = Value(lastSeenAt);
  static Insertable<WebSession> custom({
    Expression<String>? id,
    Expression<int>? createdAt,
    Expression<int>? lastSeenAt,
    Expression<String>? clientIp,
    Expression<String>? userAgent,
    Expression<int>? isRevoked,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (createdAt != null) 'created_at': createdAt,
      if (lastSeenAt != null) 'last_seen_at': lastSeenAt,
      if (clientIp != null) 'client_ip': clientIp,
      if (userAgent != null) 'user_agent': userAgent,
      if (isRevoked != null) 'is_revoked': isRevoked,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WebSessionsCompanion copyWith({
    Value<String>? id,
    Value<int>? createdAt,
    Value<int>? lastSeenAt,
    Value<String>? clientIp,
    Value<String>? userAgent,
    Value<int>? isRevoked,
    Value<int>? rowid,
  }) {
    return WebSessionsCompanion(
      id: id ?? this.id,
      createdAt: createdAt ?? this.createdAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      clientIp: clientIp ?? this.clientIp,
      userAgent: userAgent ?? this.userAgent,
      isRevoked: isRevoked ?? this.isRevoked,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (lastSeenAt.present) {
      map['last_seen_at'] = Variable<int>(lastSeenAt.value);
    }
    if (clientIp.present) {
      map['client_ip'] = Variable<String>(clientIp.value);
    }
    if (userAgent.present) {
      map['user_agent'] = Variable<String>(userAgent.value);
    }
    if (isRevoked.present) {
      map['is_revoked'] = Variable<int>(isRevoked.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WebSessionsCompanion(')
          ..write('id: $id, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastSeenAt: $lastSeenAt, ')
          ..write('clientIp: $clientIp, ')
          ..write('userAgent: $userAgent, ')
          ..write('isRevoked: $isRevoked, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $WorkspacesTable workspaces = $WorkspacesTable(this);
  late final $ArchiveFoldersTable archiveFolders = $ArchiveFoldersTable(this);
  late final $DocumentsTable documents = $DocumentsTable(this);
  late final $ActionItemsTable actionItems = $ActionItemsTable(this);
  late final $AttachmentsTable attachments = $AttachmentsTable(this);
  late final $TagsTable tags = $TagsTable(this);
  late final $DocumentTagsTable documentTags = $DocumentTagsTable(this);
  late final $DocumentLinksTable documentLinks = $DocumentLinksTable(this);
  late final $DossiersTable dossiers = $DossiersTable(this);
  late final $DossierRequirementsTable dossierRequirements =
      $DossierRequirementsTable(this);
  late final $AuditEntriesTable auditEntries = $AuditEntriesTable(this);
  late final $SavedPresetsTable savedPresets = $SavedPresetsTable(this);
  late final $PairedDevicesTable pairedDevices = $PairedDevicesTable(this);
  late final $SyncChangelogsTable syncChangelogs = $SyncChangelogsTable(this);
  late final $SyncBlobQueuesTable syncBlobQueues = $SyncBlobQueuesTable(this);
  late final $SyncConflictsTable syncConflicts = $SyncConflictsTable(this);
  late final $SmartFoldersTable smartFolders = $SmartFoldersTable(this);
  late final $RoutingRulesTable routingRules = $RoutingRulesTable(this);
  late final $FolderClassifierTermsTable folderClassifierTerms =
      $FolderClassifierTermsTable(this);
  late final $RoutingBatchesTable routingBatches = $RoutingBatchesTable(this);
  late final $WebSessionsTable webSessions = $WebSessionsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    workspaces,
    archiveFolders,
    documents,
    actionItems,
    attachments,
    tags,
    documentTags,
    documentLinks,
    dossiers,
    dossierRequirements,
    auditEntries,
    savedPresets,
    pairedDevices,
    syncChangelogs,
    syncBlobQueues,
    syncConflicts,
    smartFolders,
    routingRules,
    folderClassifierTerms,
    routingBatches,
    webSessions,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'attachments',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('attachments', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'archive_folders',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('folder_classifier_terms', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$WorkspacesTableCreateCompanionBuilder = WorkspacesCompanion Function({
  required String id,
  required String name,
  Value<String?> icon,
  Value<String?> colorHex,
  Value<int> isPrivate,
  Value<int> sortOrder,
  Value<int> isDeleted,
  Value<int?> deletedAt,
  required String hlcUpdatedAt,
  required String originDeviceId,
  Value<String> fieldHlcsJson,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$WorkspacesTableUpdateCompanionBuilder = WorkspacesCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String?> icon,
  Value<String?> colorHex,
  Value<int> isPrivate,
  Value<int> sortOrder,
  Value<int> isDeleted,
  Value<int?> deletedAt,
  Value<String> hlcUpdatedAt,
  Value<String> originDeviceId,
  Value<String> fieldHlcsJson,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$WorkspacesTableReferences
    extends BaseReferences<_$AppDatabase, $WorkspacesTable, Workspace> {
  $$WorkspacesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ArchiveFoldersTable, List<ArchiveFolder>>
  _archiveFoldersRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.archiveFolders,
    aliasName: 'workspaces__id__archive_folders__workspace_id',
  );

  $$ArchiveFoldersTableProcessedTableManager get archiveFoldersRefs {
    final manager = $$ArchiveFoldersTableTableManager(
      $_db,
      $_db.archiveFolders,
    ).filter((f) => f.workspaceId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_archiveFoldersRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$DocumentsTable, List<Document>>
  _documentsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.documents,
    aliasName: 'workspaces__id__documents__workspace_id',
  );

  $$DocumentsTableProcessedTableManager get documentsRefs {
    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.workspaceId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_documentsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$DossiersTable, List<Dossier>> _dossiersRefsTable(
    _$AppDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.dossiers,
    aliasName: 'workspaces__id__dossiers__workspace_id',
  );

  $$DossiersTableProcessedTableManager get dossiersRefs {
    final manager = $$DossiersTableTableManager(
      $_db,
      $_db.dossiers,
    ).filter((f) => f.workspaceId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_dossiersRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$SmartFoldersTable, List<SmartFolder>>
  _smartFoldersRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.smartFolders,
    aliasName: 'workspaces__id__smart_folders__workspace_id',
  );

  $$SmartFoldersTableProcessedTableManager get smartFoldersRefs {
    final manager = $$SmartFoldersTableTableManager(
      $_db,
      $_db.smartFolders,
    ).filter((f) => f.workspaceId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_smartFoldersRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$RoutingRulesTable, List<RoutingRule>>
  _routingRulesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.routingRules,
    aliasName: 'workspaces__id__routing_rules__workspace_id',
  );

  $$RoutingRulesTableProcessedTableManager get routingRulesRefs {
    final manager = $$RoutingRulesTableTableManager(
      $_db,
      $_db.routingRules,
    ).filter((f) => f.workspaceId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_routingRulesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$WorkspacesTableFilterComposer
    extends Composer<_$AppDatabase, $WorkspacesTable> {
  $$WorkspacesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get icon => $composableBuilder(
    column: $table.icon,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get colorHex => $composableBuilder(
    column: $table.colorHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isPrivate => $composableBuilder(
    column: $table.isPrivate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> archiveFoldersRefs(
    Expression<bool> Function($$ArchiveFoldersTableFilterComposer f) f,
  ) {
    final $$ArchiveFoldersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.workspaceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableFilterComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> documentsRefs(
    Expression<bool> Function($$DocumentsTableFilterComposer f) f,
  ) {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.workspaceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> dossiersRefs(
    Expression<bool> Function($$DossiersTableFilterComposer f) f,
  ) {
    final $$DossiersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.dossiers,
      getReferencedColumn: (t) => t.workspaceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DossiersTableFilterComposer(
            $db: $db,
            $table: $db.dossiers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> smartFoldersRefs(
    Expression<bool> Function($$SmartFoldersTableFilterComposer f) f,
  ) {
    final $$SmartFoldersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.smartFolders,
      getReferencedColumn: (t) => t.workspaceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SmartFoldersTableFilterComposer(
            $db: $db,
            $table: $db.smartFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> routingRulesRefs(
    Expression<bool> Function($$RoutingRulesTableFilterComposer f) f,
  ) {
    final $$RoutingRulesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.routingRules,
      getReferencedColumn: (t) => t.workspaceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RoutingRulesTableFilterComposer(
            $db: $db,
            $table: $db.routingRules,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$WorkspacesTableOrderingComposer
    extends Composer<_$AppDatabase, $WorkspacesTable> {
  $$WorkspacesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get icon => $composableBuilder(
    column: $table.icon,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get colorHex => $composableBuilder(
    column: $table.colorHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isPrivate => $composableBuilder(
    column: $table.isPrivate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$WorkspacesTableAnnotationComposer
    extends Composer<_$AppDatabase, $WorkspacesTable> {
  $$WorkspacesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get icon =>
      $composableBuilder(column: $table.icon, builder: (column) => column);

  GeneratedColumn<String> get colorHex =>
      $composableBuilder(column: $table.colorHex, builder: (column) => column);

  GeneratedColumn<int> get isPrivate =>
      $composableBuilder(column: $table.isPrivate, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  Expression<T> archiveFoldersRefs<T extends Object>(
    Expression<T> Function($$ArchiveFoldersTableAnnotationComposer a) f,
  ) {
    final $$ArchiveFoldersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.workspaceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableAnnotationComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> documentsRefs<T extends Object>(
    Expression<T> Function($$DocumentsTableAnnotationComposer a) f,
  ) {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.workspaceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> dossiersRefs<T extends Object>(
    Expression<T> Function($$DossiersTableAnnotationComposer a) f,
  ) {
    final $$DossiersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.dossiers,
      getReferencedColumn: (t) => t.workspaceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DossiersTableAnnotationComposer(
            $db: $db,
            $table: $db.dossiers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> smartFoldersRefs<T extends Object>(
    Expression<T> Function($$SmartFoldersTableAnnotationComposer a) f,
  ) {
    final $$SmartFoldersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.smartFolders,
      getReferencedColumn: (t) => t.workspaceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SmartFoldersTableAnnotationComposer(
            $db: $db,
            $table: $db.smartFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> routingRulesRefs<T extends Object>(
    Expression<T> Function($$RoutingRulesTableAnnotationComposer a) f,
  ) {
    final $$RoutingRulesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.routingRules,
      getReferencedColumn: (t) => t.workspaceId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RoutingRulesTableAnnotationComposer(
            $db: $db,
            $table: $db.routingRules,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$WorkspacesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WorkspacesTable,
          Workspace,
          $$WorkspacesTableFilterComposer,
          $$WorkspacesTableOrderingComposer,
          $$WorkspacesTableAnnotationComposer,
          $$WorkspacesTableCreateCompanionBuilder,
          $$WorkspacesTableUpdateCompanionBuilder,
          (Workspace, $$WorkspacesTableReferences),
          Workspace,
          PrefetchHooks Function({
            bool archiveFoldersRefs,
            bool documentsRefs,
            bool dossiersRefs,
            bool smartFoldersRefs,
            bool routingRulesRefs,
          })
        > {
  $$WorkspacesTableTableManager(_$AppDatabase db, $WorkspacesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WorkspacesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WorkspacesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WorkspacesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> icon = const Value.absent(),
                Value<String?> colorHex = const Value.absent(),
                Value<int> isPrivate = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<String> fieldHlcsJson = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WorkspacesCompanion(
                id: id,
                name: name,
                icon: icon,
                colorHex: colorHex,
                isPrivate: isPrivate,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                deletedAt: deletedAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                fieldHlcsJson: fieldHlcsJson,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                Value<String?> icon = const Value.absent(),
                Value<String?> colorHex = const Value.absent(),
                Value<int> isPrivate = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                Value<String> fieldHlcsJson = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => WorkspacesCompanion.insert(
                id: id,
                name: name,
                icon: icon,
                colorHex: colorHex,
                isPrivate: isPrivate,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                deletedAt: deletedAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                fieldHlcsJson: fieldHlcsJson,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WorkspacesTable, Workspace>(table),
                  $$WorkspacesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                archiveFoldersRefs = false,
                documentsRefs = false,
                dossiersRefs = false,
                smartFoldersRefs = false,
                routingRulesRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (archiveFoldersRefs) db.archiveFolders,
                    if (documentsRefs) db.documents,
                    if (dossiersRefs) db.dossiers,
                    if (smartFoldersRefs) db.smartFolders,
                    if (routingRulesRefs) db.routingRules,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (archiveFoldersRefs)
                        await $_getPrefetchedDataByColumns<
                          Workspace,
                          $WorkspacesTable,
                          ArchiveFolder,
                          $ArchiveFoldersTable
                        >(
                          currentTable: table,
                          referencedTable: $$WorkspacesTableReferences
                              ._archiveFoldersRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$WorkspacesTableReferences(
                                db,
                                table,
                                p0,
                              ).archiveFoldersRefs,
                          currentColumn: 'id',
                          referencedColumn: 'workspace_id',
                          typedResults: items,
                        ),
                      if (documentsRefs)
                        await $_getPrefetchedDataByColumns<
                          Workspace,
                          $WorkspacesTable,
                          Document,
                          $DocumentsTable
                        >(
                          currentTable: table,
                          referencedTable: $$WorkspacesTableReferences
                              ._documentsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$WorkspacesTableReferences(
                                db,
                                table,
                                p0,
                              ).documentsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'workspace_id',
                          typedResults: items,
                        ),
                      if (dossiersRefs)
                        await $_getPrefetchedDataByColumns<
                          Workspace,
                          $WorkspacesTable,
                          Dossier,
                          $DossiersTable
                        >(
                          currentTable: table,
                          referencedTable: $$WorkspacesTableReferences
                              ._dossiersRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$WorkspacesTableReferences(
                                db,
                                table,
                                p0,
                              ).dossiersRefs,
                          currentColumn: 'id',
                          referencedColumn: 'workspace_id',
                          typedResults: items,
                        ),
                      if (smartFoldersRefs)
                        await $_getPrefetchedDataByColumns<
                          Workspace,
                          $WorkspacesTable,
                          SmartFolder,
                          $SmartFoldersTable
                        >(
                          currentTable: table,
                          referencedTable: $$WorkspacesTableReferences
                              ._smartFoldersRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$WorkspacesTableReferences(
                                db,
                                table,
                                p0,
                              ).smartFoldersRefs,
                          currentColumn: 'id',
                          referencedColumn: 'workspace_id',
                          typedResults: items,
                        ),
                      if (routingRulesRefs)
                        await $_getPrefetchedDataByColumns<
                          Workspace,
                          $WorkspacesTable,
                          RoutingRule,
                          $RoutingRulesTable
                        >(
                          currentTable: table,
                          referencedTable: $$WorkspacesTableReferences
                              ._routingRulesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$WorkspacesTableReferences(
                                db,
                                table,
                                p0,
                              ).routingRulesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'workspace_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$WorkspacesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WorkspacesTable,
      Workspace,
      $$WorkspacesTableFilterComposer,
      $$WorkspacesTableOrderingComposer,
      $$WorkspacesTableAnnotationComposer,
      $$WorkspacesTableCreateCompanionBuilder,
      $$WorkspacesTableUpdateCompanionBuilder,
      (Workspace, $$WorkspacesTableReferences),
      Workspace,
      PrefetchHooks Function({
        bool archiveFoldersRefs,
        bool documentsRefs,
        bool dossiersRefs,
        bool smartFoldersRefs,
        bool routingRulesRefs,
      })
    >;
typedef $$ArchiveFoldersTableCreateCompanionBuilder =
    ArchiveFoldersCompanion Function({
      required String id,
      required String workspaceId,
      Value<String?> parentId,
      required String name,
      Value<String?> description,
      Value<String?> icon,
      Value<String?> colorHex,
      Value<int> isPinnedOffline,
      Value<int> sortOrder,
      Value<int> isDeleted,
      required String hlcUpdatedAt,
      required String originDeviceId,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$ArchiveFoldersTableUpdateCompanionBuilder =
    ArchiveFoldersCompanion Function({
      Value<String> id,
      Value<String> workspaceId,
      Value<String?> parentId,
      Value<String> name,
      Value<String?> description,
      Value<String?> icon,
      Value<String?> colorHex,
      Value<int> isPinnedOffline,
      Value<int> sortOrder,
      Value<int> isDeleted,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> createdAt,
      Value<int> rowid,
    });

final class $$ArchiveFoldersTableReferences
    extends BaseReferences<_$AppDatabase, $ArchiveFoldersTable, ArchiveFolder> {
  $$ArchiveFoldersTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $WorkspacesTable _workspaceIdTable(_$AppDatabase db) => db.workspaces
      .createAlias('archive_folders__workspace_id__workspaces__id');

  $$WorkspacesTableProcessedTableManager get workspaceId {
    final $_column = $_itemColumn<String>('workspace_id')!;

    final manager = $$WorkspacesTableTableManager(
      $_db,
      $_db.workspaces,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_workspaceIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ArchiveFoldersTable _parentIdTable(_$AppDatabase db) => db
      .archiveFolders
      .createAlias('archive_folders__parent_id__archive_folders__id');

  $$ArchiveFoldersTableProcessedTableManager? get parentId {
    final $_column = $_itemColumn<String>('parent_id');
    if ($_column == null) return null;
    final manager = $$ArchiveFoldersTableTableManager(
      $_db,
      $_db.archiveFolders,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_parentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$DocumentsTable, List<Document>>
  _documentsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.documents,
    aliasName: 'archive_folders__id__documents__folder_id',
  );

  $$DocumentsTableProcessedTableManager get documentsRefs {
    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.folderId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_documentsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$RoutingRulesTable, List<RoutingRule>>
  _routingRulesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.routingRules,
    aliasName: 'archive_folders__id__routing_rules__target_folder_id',
  );

  $$RoutingRulesTableProcessedTableManager get routingRulesRefs {
    final manager = $$RoutingRulesTableTableManager(
      $_db,
      $_db.routingRules,
    ).filter((f) => f.targetFolderId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_routingRulesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $FolderClassifierTermsTable,
    List<FolderClassifierTerm>
  >
  _folderClassifierTermsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.folderClassifierTerms,
        aliasName: 'archive_folders__id__folder_classifier_terms__folder_id',
      );

  $$FolderClassifierTermsTableProcessedTableManager
  get folderClassifierTermsRefs {
    final manager = $$FolderClassifierTermsTableTableManager(
      $_db,
      $_db.folderClassifierTerms,
    ).filter((f) => f.folderId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _folderClassifierTermsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ArchiveFoldersTableFilterComposer
    extends Composer<_$AppDatabase, $ArchiveFoldersTable> {
  $$ArchiveFoldersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get icon => $composableBuilder(
    column: $table.icon,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get colorHex => $composableBuilder(
    column: $table.colorHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isPinnedOffline => $composableBuilder(
    column: $table.isPinnedOffline,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$WorkspacesTableFilterComposer get workspaceId {
    final $$WorkspacesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableFilterComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ArchiveFoldersTableFilterComposer get parentId {
    final $$ArchiveFoldersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableFilterComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> documentsRefs(
    Expression<bool> Function($$DocumentsTableFilterComposer f) f,
  ) {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.folderId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> routingRulesRefs(
    Expression<bool> Function($$RoutingRulesTableFilterComposer f) f,
  ) {
    final $$RoutingRulesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.routingRules,
      getReferencedColumn: (t) => t.targetFolderId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RoutingRulesTableFilterComposer(
            $db: $db,
            $table: $db.routingRules,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> folderClassifierTermsRefs(
    Expression<bool> Function($$FolderClassifierTermsTableFilterComposer f) f,
  ) {
    final $$FolderClassifierTermsTableFilterComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.folderClassifierTerms,
          getReferencedColumn: (t) => t.folderId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$FolderClassifierTermsTableFilterComposer(
                $db: $db,
                $table: $db.folderClassifierTerms,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$ArchiveFoldersTableOrderingComposer
    extends Composer<_$AppDatabase, $ArchiveFoldersTable> {
  $$ArchiveFoldersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get icon => $composableBuilder(
    column: $table.icon,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get colorHex => $composableBuilder(
    column: $table.colorHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isPinnedOffline => $composableBuilder(
    column: $table.isPinnedOffline,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$WorkspacesTableOrderingComposer get workspaceId {
    final $$WorkspacesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableOrderingComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ArchiveFoldersTableOrderingComposer get parentId {
    final $$ArchiveFoldersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableOrderingComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ArchiveFoldersTableAnnotationComposer
    extends Composer<_$AppDatabase, $ArchiveFoldersTable> {
  $$ArchiveFoldersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get icon =>
      $composableBuilder(column: $table.icon, builder: (column) => column);

  GeneratedColumn<String> get colorHex =>
      $composableBuilder(column: $table.colorHex, builder: (column) => column);

  GeneratedColumn<int> get isPinnedOffline => $composableBuilder(
    column: $table.isPinnedOffline,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$WorkspacesTableAnnotationComposer get workspaceId {
    final $$WorkspacesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableAnnotationComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ArchiveFoldersTableAnnotationComposer get parentId {
    final $$ArchiveFoldersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableAnnotationComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> documentsRefs<T extends Object>(
    Expression<T> Function($$DocumentsTableAnnotationComposer a) f,
  ) {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.folderId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> routingRulesRefs<T extends Object>(
    Expression<T> Function($$RoutingRulesTableAnnotationComposer a) f,
  ) {
    final $$RoutingRulesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.routingRules,
      getReferencedColumn: (t) => t.targetFolderId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RoutingRulesTableAnnotationComposer(
            $db: $db,
            $table: $db.routingRules,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> folderClassifierTermsRefs<T extends Object>(
    Expression<T> Function($$FolderClassifierTermsTableAnnotationComposer a) f,
  ) {
    final $$FolderClassifierTermsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.folderClassifierTerms,
          getReferencedColumn: (t) => t.folderId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$FolderClassifierTermsTableAnnotationComposer(
                $db: $db,
                $table: $db.folderClassifierTerms,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$ArchiveFoldersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ArchiveFoldersTable,
          ArchiveFolder,
          $$ArchiveFoldersTableFilterComposer,
          $$ArchiveFoldersTableOrderingComposer,
          $$ArchiveFoldersTableAnnotationComposer,
          $$ArchiveFoldersTableCreateCompanionBuilder,
          $$ArchiveFoldersTableUpdateCompanionBuilder,
          (ArchiveFolder, $$ArchiveFoldersTableReferences),
          ArchiveFolder,
          PrefetchHooks Function({
            bool workspaceId,
            bool parentId,
            bool documentsRefs,
            bool routingRulesRefs,
            bool folderClassifierTermsRefs,
          })
        > {
  $$ArchiveFoldersTableTableManager(
    _$AppDatabase db,
    $ArchiveFoldersTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ArchiveFoldersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ArchiveFoldersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ArchiveFoldersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> workspaceId = const Value.absent(),
                Value<String?> parentId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> description = const Value.absent(),
                Value<String?> icon = const Value.absent(),
                Value<String?> colorHex = const Value.absent(),
                Value<int> isPinnedOffline = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ArchiveFoldersCompanion(
                id: id,
                workspaceId: workspaceId,
                parentId: parentId,
                name: name,
                description: description,
                icon: icon,
                colorHex: colorHex,
                isPinnedOffline: isPinnedOffline,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String workspaceId,
                Value<String?> parentId = const Value.absent(),
                required String name,
                Value<String?> description = const Value.absent(),
                Value<String?> icon = const Value.absent(),
                Value<String?> colorHex = const Value.absent(),
                Value<int> isPinnedOffline = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => ArchiveFoldersCompanion.insert(
                id: id,
                workspaceId: workspaceId,
                parentId: parentId,
                name: name,
                description: description,
                icon: icon,
                colorHex: colorHex,
                isPinnedOffline: isPinnedOffline,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ArchiveFoldersTable, ArchiveFolder>(table),
                  $$ArchiveFoldersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                workspaceId = false,
                parentId = false,
                documentsRefs = false,
                routingRulesRefs = false,
                folderClassifierTermsRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (documentsRefs) db.documents,
                    if (routingRulesRefs) db.routingRules,
                    if (folderClassifierTermsRefs) db.folderClassifierTerms,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (workspaceId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.workspaceId,
                            referencedTable: $$ArchiveFoldersTableReferences
                                ._workspaceIdTable(db),
                            referencedColumn: $$ArchiveFoldersTableReferences
                                ._workspaceIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (parentId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.parentId,
                            referencedTable: $$ArchiveFoldersTableReferences
                                ._parentIdTable(db),
                            referencedColumn: $$ArchiveFoldersTableReferences
                                ._parentIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (documentsRefs)
                        await $_getPrefetchedDataByColumns<
                          ArchiveFolder,
                          $ArchiveFoldersTable,
                          Document,
                          $DocumentsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ArchiveFoldersTableReferences
                              ._documentsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ArchiveFoldersTableReferences(
                                db,
                                table,
                                p0,
                              ).documentsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'folder_id',
                          typedResults: items,
                        ),
                      if (routingRulesRefs)
                        await $_getPrefetchedDataByColumns<
                          ArchiveFolder,
                          $ArchiveFoldersTable,
                          RoutingRule,
                          $RoutingRulesTable
                        >(
                          currentTable: table,
                          referencedTable: $$ArchiveFoldersTableReferences
                              ._routingRulesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ArchiveFoldersTableReferences(
                                db,
                                table,
                                p0,
                              ).routingRulesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'target_folder_id',
                          typedResults: items,
                        ),
                      if (folderClassifierTermsRefs)
                        await $_getPrefetchedDataByColumns<
                          ArchiveFolder,
                          $ArchiveFoldersTable,
                          FolderClassifierTerm,
                          $FolderClassifierTermsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ArchiveFoldersTableReferences
                              ._folderClassifierTermsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ArchiveFoldersTableReferences(
                                db,
                                table,
                                p0,
                              ).folderClassifierTermsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'folder_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$ArchiveFoldersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ArchiveFoldersTable,
      ArchiveFolder,
      $$ArchiveFoldersTableFilterComposer,
      $$ArchiveFoldersTableOrderingComposer,
      $$ArchiveFoldersTableAnnotationComposer,
      $$ArchiveFoldersTableCreateCompanionBuilder,
      $$ArchiveFoldersTableUpdateCompanionBuilder,
      (ArchiveFolder, $$ArchiveFoldersTableReferences),
      ArchiveFolder,
      PrefetchHooks Function({
        bool workspaceId,
        bool parentId,
        bool documentsRefs,
        bool routingRulesRefs,
        bool folderClassifierTermsRefs,
      })
    >;
typedef $$DocumentsTableCreateCompanionBuilder = DocumentsCompanion Function({
  required String id,
  required String workspaceId,
  required String docType,
  required String title,
  Value<String?> docNumber,
  Value<String?> externalNumber,
  Value<String?> issuer,
  Value<String?> ownerName,
  Value<String?> category,
  Value<int?> issueDate,
  Value<int?> dueDate,
  Value<int> leadTimeDays,
  Value<int> isPerpetual,
  Value<String> deadlineMode,
  Value<int?> workdaysCount,
  Value<String> bufferDaysJson,
  Value<String?> statusOverride,
  Value<String?> recurrenceRule,
  Value<String?> parentVersionId,
  Value<double?> estimatedCost,
  Value<String> currency,
  Value<double?> costAmount,
  Value<String> costCurrency,
  Value<String?> physicalLocation,
  Value<String> custodyStatus,
  Value<String?> custodyHolder,
  Value<int?> custodyGivenAt,
  Value<int?> custodyReturnDue,
  Value<String> customFieldsJson,
  Value<String?> notes,
  Value<int> isInbox,
  Value<String?> folderId,
  Value<int> isArchived,
  Value<int?> archivedAt,
  Value<String> physicalStatus,
  Value<String?> inventoryCode,
  Value<int?> retentionUntil,
  Value<int> isLocked,
  Value<int> isPinnedOffline,
  Value<String?> autoRoutedRuleId,
  Value<double?> routingConfidence,
  Value<int> routingConfirmed,
  Value<int> isDeleted,
  Value<int?> deletedAt,
  required String hlcUpdatedAt,
  required String originDeviceId,
  Value<String> fieldHlcsJson,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$DocumentsTableUpdateCompanionBuilder = DocumentsCompanion Function({
  Value<String> id,
  Value<String> workspaceId,
  Value<String> docType,
  Value<String> title,
  Value<String?> docNumber,
  Value<String?> externalNumber,
  Value<String?> issuer,
  Value<String?> ownerName,
  Value<String?> category,
  Value<int?> issueDate,
  Value<int?> dueDate,
  Value<int> leadTimeDays,
  Value<int> isPerpetual,
  Value<String> deadlineMode,
  Value<int?> workdaysCount,
  Value<String> bufferDaysJson,
  Value<String?> statusOverride,
  Value<String?> recurrenceRule,
  Value<String?> parentVersionId,
  Value<double?> estimatedCost,
  Value<String> currency,
  Value<double?> costAmount,
  Value<String> costCurrency,
  Value<String?> physicalLocation,
  Value<String> custodyStatus,
  Value<String?> custodyHolder,
  Value<int?> custodyGivenAt,
  Value<int?> custodyReturnDue,
  Value<String> customFieldsJson,
  Value<String?> notes,
  Value<int> isInbox,
  Value<String?> folderId,
  Value<int> isArchived,
  Value<int?> archivedAt,
  Value<String> physicalStatus,
  Value<String?> inventoryCode,
  Value<int?> retentionUntil,
  Value<int> isLocked,
  Value<int> isPinnedOffline,
  Value<String?> autoRoutedRuleId,
  Value<double?> routingConfidence,
  Value<int> routingConfirmed,
  Value<int> isDeleted,
  Value<int?> deletedAt,
  Value<String> hlcUpdatedAt,
  Value<String> originDeviceId,
  Value<String> fieldHlcsJson,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$DocumentsTableReferences
    extends BaseReferences<_$AppDatabase, $DocumentsTable, Document> {
  $$DocumentsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $WorkspacesTable _workspaceIdTable(_$AppDatabase db) =>
      db.workspaces.createAlias('documents__workspace_id__workspaces__id');

  $$WorkspacesTableProcessedTableManager get workspaceId {
    final $_column = $_itemColumn<String>('workspace_id')!;

    final manager = $$WorkspacesTableTableManager(
      $_db,
      $_db.workspaces,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_workspaceIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ArchiveFoldersTable _folderIdTable(_$AppDatabase db) => db
      .archiveFolders
      .createAlias('documents__folder_id__archive_folders__id');

  $$ArchiveFoldersTableProcessedTableManager? get folderId {
    final $_column = $_itemColumn<String>('folder_id');
    if ($_column == null) return null;
    final manager = $$ArchiveFoldersTableTableManager(
      $_db,
      $_db.archiveFolders,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_folderIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$ActionItemsTable, List<ActionItem>>
  _actionItemsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.actionItems,
    aliasName: 'documents__id__action_items__document_id',
  );

  $$ActionItemsTableProcessedTableManager get actionItemsRefs {
    final manager = $$ActionItemsTableTableManager(
      $_db,
      $_db.actionItems,
    ).filter((f) => f.documentId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_actionItemsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$AttachmentsTable, List<Attachment>>
  _attachmentsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.attachments,
    aliasName: 'documents__id__attachments__document_id',
  );

  $$AttachmentsTableProcessedTableManager get attachmentsRefs {
    final manager = $$AttachmentsTableTableManager(
      $_db,
      $_db.attachments,
    ).filter((f) => f.documentId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_attachmentsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$DocumentTagsTable, List<DocumentTag>>
  _documentTagsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.documentTags,
    aliasName: 'documents__id__document_tags__document_id',
  );

  $$DocumentTagsTableProcessedTableManager get documentTagsRefs {
    final manager = $$DocumentTagsTableTableManager(
      $_db,
      $_db.documentTags,
    ).filter((f) => f.documentId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_documentTagsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $DossierRequirementsTable,
    List<DossierRequirement>
  >
  _dossierRequirementsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.dossierRequirements,
        aliasName: 'documents__id__dossier_requirements__linked_document_id',
      );

  $$DossierRequirementsTableProcessedTableManager get dossierRequirementsRefs {
    final manager =
        $$DossierRequirementsTableTableManager(
          $_db,
          $_db.dossierRequirements,
        ).filter(
          (f) => f.linkedDocumentId.id.sqlEquals($_itemColumn<String>('id')!),
        );

    final cache = $_typedResult.readTableOrNull(
      _dossierRequirementsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$AuditEntriesTable, List<AuditEntry>>
  _auditEntriesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.auditEntries,
    aliasName: 'documents__id__audit_log__document_id',
  );

  $$AuditEntriesTableProcessedTableManager get auditEntriesRefs {
    final manager = $$AuditEntriesTableTableManager(
      $_db,
      $_db.auditEntries,
    ).filter((f) => f.documentId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_auditEntriesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$DocumentsTableFilterComposer
    extends Composer<_$AppDatabase, $DocumentsTable> {
  $$DocumentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get docType => $composableBuilder(
    column: $table.docType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get docNumber => $composableBuilder(
    column: $table.docNumber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get externalNumber => $composableBuilder(
    column: $table.externalNumber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get issuer => $composableBuilder(
    column: $table.issuer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerName => $composableBuilder(
    column: $table.ownerName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get issueDate => $composableBuilder(
    column: $table.issueDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dueDate => $composableBuilder(
    column: $table.dueDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get leadTimeDays => $composableBuilder(
    column: $table.leadTimeDays,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isPerpetual => $composableBuilder(
    column: $table.isPerpetual,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deadlineMode => $composableBuilder(
    column: $table.deadlineMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get workdaysCount => $composableBuilder(
    column: $table.workdaysCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bufferDaysJson => $composableBuilder(
    column: $table.bufferDaysJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get statusOverride => $composableBuilder(
    column: $table.statusOverride,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recurrenceRule => $composableBuilder(
    column: $table.recurrenceRule,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get parentVersionId => $composableBuilder(
    column: $table.parentVersionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get estimatedCost => $composableBuilder(
    column: $table.estimatedCost,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get costAmount => $composableBuilder(
    column: $table.costAmount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get costCurrency => $composableBuilder(
    column: $table.costCurrency,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get physicalLocation => $composableBuilder(
    column: $table.physicalLocation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get custodyStatus => $composableBuilder(
    column: $table.custodyStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get custodyHolder => $composableBuilder(
    column: $table.custodyHolder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get custodyGivenAt => $composableBuilder(
    column: $table.custodyGivenAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get custodyReturnDue => $composableBuilder(
    column: $table.custodyReturnDue,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get customFieldsJson => $composableBuilder(
    column: $table.customFieldsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isInbox => $composableBuilder(
    column: $table.isInbox,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isArchived => $composableBuilder(
    column: $table.isArchived,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get archivedAt => $composableBuilder(
    column: $table.archivedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get physicalStatus => $composableBuilder(
    column: $table.physicalStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get inventoryCode => $composableBuilder(
    column: $table.inventoryCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get retentionUntil => $composableBuilder(
    column: $table.retentionUntil,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isLocked => $composableBuilder(
    column: $table.isLocked,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isPinnedOffline => $composableBuilder(
    column: $table.isPinnedOffline,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get autoRoutedRuleId => $composableBuilder(
    column: $table.autoRoutedRuleId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get routingConfidence => $composableBuilder(
    column: $table.routingConfidence,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get routingConfirmed => $composableBuilder(
    column: $table.routingConfirmed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$WorkspacesTableFilterComposer get workspaceId {
    final $$WorkspacesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableFilterComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ArchiveFoldersTableFilterComposer get folderId {
    final $$ArchiveFoldersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableFilterComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> actionItemsRefs(
    Expression<bool> Function($$ActionItemsTableFilterComposer f) f,
  ) {
    final $$ActionItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.actionItems,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ActionItemsTableFilterComposer(
            $db: $db,
            $table: $db.actionItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> attachmentsRefs(
    Expression<bool> Function($$AttachmentsTableFilterComposer f) f,
  ) {
    final $$AttachmentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.attachments,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableFilterComposer(
            $db: $db,
            $table: $db.attachments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> documentTagsRefs(
    Expression<bool> Function($$DocumentTagsTableFilterComposer f) f,
  ) {
    final $$DocumentTagsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.documentTags,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentTagsTableFilterComposer(
            $db: $db,
            $table: $db.documentTags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> dossierRequirementsRefs(
    Expression<bool> Function($$DossierRequirementsTableFilterComposer f) f,
  ) {
    final $$DossierRequirementsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.dossierRequirements,
      getReferencedColumn: (t) => t.linkedDocumentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DossierRequirementsTableFilterComposer(
            $db: $db,
            $table: $db.dossierRequirements,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> auditEntriesRefs(
    Expression<bool> Function($$AuditEntriesTableFilterComposer f) f,
  ) {
    final $$AuditEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.auditEntries,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AuditEntriesTableFilterComposer(
            $db: $db,
            $table: $db.auditEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$DocumentsTableOrderingComposer
    extends Composer<_$AppDatabase, $DocumentsTable> {
  $$DocumentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get docType => $composableBuilder(
    column: $table.docType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get docNumber => $composableBuilder(
    column: $table.docNumber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get externalNumber => $composableBuilder(
    column: $table.externalNumber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get issuer => $composableBuilder(
    column: $table.issuer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerName => $composableBuilder(
    column: $table.ownerName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get issueDate => $composableBuilder(
    column: $table.issueDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dueDate => $composableBuilder(
    column: $table.dueDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get leadTimeDays => $composableBuilder(
    column: $table.leadTimeDays,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isPerpetual => $composableBuilder(
    column: $table.isPerpetual,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deadlineMode => $composableBuilder(
    column: $table.deadlineMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get workdaysCount => $composableBuilder(
    column: $table.workdaysCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bufferDaysJson => $composableBuilder(
    column: $table.bufferDaysJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get statusOverride => $composableBuilder(
    column: $table.statusOverride,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recurrenceRule => $composableBuilder(
    column: $table.recurrenceRule,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get parentVersionId => $composableBuilder(
    column: $table.parentVersionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get estimatedCost => $composableBuilder(
    column: $table.estimatedCost,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get costAmount => $composableBuilder(
    column: $table.costAmount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get costCurrency => $composableBuilder(
    column: $table.costCurrency,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get physicalLocation => $composableBuilder(
    column: $table.physicalLocation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get custodyStatus => $composableBuilder(
    column: $table.custodyStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get custodyHolder => $composableBuilder(
    column: $table.custodyHolder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get custodyGivenAt => $composableBuilder(
    column: $table.custodyGivenAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get custodyReturnDue => $composableBuilder(
    column: $table.custodyReturnDue,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get customFieldsJson => $composableBuilder(
    column: $table.customFieldsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isInbox => $composableBuilder(
    column: $table.isInbox,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isArchived => $composableBuilder(
    column: $table.isArchived,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get archivedAt => $composableBuilder(
    column: $table.archivedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get physicalStatus => $composableBuilder(
    column: $table.physicalStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get inventoryCode => $composableBuilder(
    column: $table.inventoryCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get retentionUntil => $composableBuilder(
    column: $table.retentionUntil,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isLocked => $composableBuilder(
    column: $table.isLocked,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isPinnedOffline => $composableBuilder(
    column: $table.isPinnedOffline,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get autoRoutedRuleId => $composableBuilder(
    column: $table.autoRoutedRuleId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get routingConfidence => $composableBuilder(
    column: $table.routingConfidence,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get routingConfirmed => $composableBuilder(
    column: $table.routingConfirmed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$WorkspacesTableOrderingComposer get workspaceId {
    final $$WorkspacesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableOrderingComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ArchiveFoldersTableOrderingComposer get folderId {
    final $$ArchiveFoldersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableOrderingComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DocumentsTableAnnotationComposer
    extends Composer<_$AppDatabase, $DocumentsTable> {
  $$DocumentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get docType =>
      $composableBuilder(column: $table.docType, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get docNumber =>
      $composableBuilder(column: $table.docNumber, builder: (column) => column);

  GeneratedColumn<String> get externalNumber => $composableBuilder(
    column: $table.externalNumber,
    builder: (column) => column,
  );

  GeneratedColumn<String> get issuer =>
      $composableBuilder(column: $table.issuer, builder: (column) => column);

  GeneratedColumn<String> get ownerName =>
      $composableBuilder(column: $table.ownerName, builder: (column) => column);

  GeneratedColumn<String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumn<int> get issueDate =>
      $composableBuilder(column: $table.issueDate, builder: (column) => column);

  GeneratedColumn<int> get dueDate =>
      $composableBuilder(column: $table.dueDate, builder: (column) => column);

  GeneratedColumn<int> get leadTimeDays => $composableBuilder(
    column: $table.leadTimeDays,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isPerpetual => $composableBuilder(
    column: $table.isPerpetual,
    builder: (column) => column,
  );

  GeneratedColumn<String> get deadlineMode => $composableBuilder(
    column: $table.deadlineMode,
    builder: (column) => column,
  );

  GeneratedColumn<int> get workdaysCount => $composableBuilder(
    column: $table.workdaysCount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get bufferDaysJson => $composableBuilder(
    column: $table.bufferDaysJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get statusOverride => $composableBuilder(
    column: $table.statusOverride,
    builder: (column) => column,
  );

  GeneratedColumn<String> get recurrenceRule => $composableBuilder(
    column: $table.recurrenceRule,
    builder: (column) => column,
  );

  GeneratedColumn<String> get parentVersionId => $composableBuilder(
    column: $table.parentVersionId,
    builder: (column) => column,
  );

  GeneratedColumn<double> get estimatedCost => $composableBuilder(
    column: $table.estimatedCost,
    builder: (column) => column,
  );

  GeneratedColumn<String> get currency =>
      $composableBuilder(column: $table.currency, builder: (column) => column);

  GeneratedColumn<double> get costAmount => $composableBuilder(
    column: $table.costAmount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get costCurrency => $composableBuilder(
    column: $table.costCurrency,
    builder: (column) => column,
  );

  GeneratedColumn<String> get physicalLocation => $composableBuilder(
    column: $table.physicalLocation,
    builder: (column) => column,
  );

  GeneratedColumn<String> get custodyStatus => $composableBuilder(
    column: $table.custodyStatus,
    builder: (column) => column,
  );

  GeneratedColumn<String> get custodyHolder => $composableBuilder(
    column: $table.custodyHolder,
    builder: (column) => column,
  );

  GeneratedColumn<int> get custodyGivenAt => $composableBuilder(
    column: $table.custodyGivenAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get custodyReturnDue => $composableBuilder(
    column: $table.custodyReturnDue,
    builder: (column) => column,
  );

  GeneratedColumn<String> get customFieldsJson => $composableBuilder(
    column: $table.customFieldsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<int> get isInbox =>
      $composableBuilder(column: $table.isInbox, builder: (column) => column);

  GeneratedColumn<int> get isArchived => $composableBuilder(
    column: $table.isArchived,
    builder: (column) => column,
  );

  GeneratedColumn<int> get archivedAt => $composableBuilder(
    column: $table.archivedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get physicalStatus => $composableBuilder(
    column: $table.physicalStatus,
    builder: (column) => column,
  );

  GeneratedColumn<String> get inventoryCode => $composableBuilder(
    column: $table.inventoryCode,
    builder: (column) => column,
  );

  GeneratedColumn<int> get retentionUntil => $composableBuilder(
    column: $table.retentionUntil,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isLocked =>
      $composableBuilder(column: $table.isLocked, builder: (column) => column);

  GeneratedColumn<int> get isPinnedOffline => $composableBuilder(
    column: $table.isPinnedOffline,
    builder: (column) => column,
  );

  GeneratedColumn<String> get autoRoutedRuleId => $composableBuilder(
    column: $table.autoRoutedRuleId,
    builder: (column) => column,
  );

  GeneratedColumn<double> get routingConfidence => $composableBuilder(
    column: $table.routingConfidence,
    builder: (column) => column,
  );

  GeneratedColumn<int> get routingConfirmed => $composableBuilder(
    column: $table.routingConfirmed,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$WorkspacesTableAnnotationComposer get workspaceId {
    final $$WorkspacesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableAnnotationComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ArchiveFoldersTableAnnotationComposer get folderId {
    final $$ArchiveFoldersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableAnnotationComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> actionItemsRefs<T extends Object>(
    Expression<T> Function($$ActionItemsTableAnnotationComposer a) f,
  ) {
    final $$ActionItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.actionItems,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ActionItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.actionItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> attachmentsRefs<T extends Object>(
    Expression<T> Function($$AttachmentsTableAnnotationComposer a) f,
  ) {
    final $$AttachmentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.attachments,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableAnnotationComposer(
            $db: $db,
            $table: $db.attachments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> documentTagsRefs<T extends Object>(
    Expression<T> Function($$DocumentTagsTableAnnotationComposer a) f,
  ) {
    final $$DocumentTagsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.documentTags,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentTagsTableAnnotationComposer(
            $db: $db,
            $table: $db.documentTags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> dossierRequirementsRefs<T extends Object>(
    Expression<T> Function($$DossierRequirementsTableAnnotationComposer a) f,
  ) {
    final $$DossierRequirementsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.dossierRequirements,
          getReferencedColumn: (t) => t.linkedDocumentId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$DossierRequirementsTableAnnotationComposer(
                $db: $db,
                $table: $db.dossierRequirements,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> auditEntriesRefs<T extends Object>(
    Expression<T> Function($$AuditEntriesTableAnnotationComposer a) f,
  ) {
    final $$AuditEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.auditEntries,
      getReferencedColumn: (t) => t.documentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AuditEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.auditEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$DocumentsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DocumentsTable,
          Document,
          $$DocumentsTableFilterComposer,
          $$DocumentsTableOrderingComposer,
          $$DocumentsTableAnnotationComposer,
          $$DocumentsTableCreateCompanionBuilder,
          $$DocumentsTableUpdateCompanionBuilder,
          (Document, $$DocumentsTableReferences),
          Document,
          PrefetchHooks Function({
            bool workspaceId,
            bool folderId,
            bool actionItemsRefs,
            bool attachmentsRefs,
            bool documentTagsRefs,
            bool dossierRequirementsRefs,
            bool auditEntriesRefs,
          })
        > {
  $$DocumentsTableTableManager(_$AppDatabase db, $DocumentsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DocumentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DocumentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DocumentsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> workspaceId = const Value.absent(),
                Value<String> docType = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> docNumber = const Value.absent(),
                Value<String?> externalNumber = const Value.absent(),
                Value<String?> issuer = const Value.absent(),
                Value<String?> ownerName = const Value.absent(),
                Value<String?> category = const Value.absent(),
                Value<int?> issueDate = const Value.absent(),
                Value<int?> dueDate = const Value.absent(),
                Value<int> leadTimeDays = const Value.absent(),
                Value<int> isPerpetual = const Value.absent(),
                Value<String> deadlineMode = const Value.absent(),
                Value<int?> workdaysCount = const Value.absent(),
                Value<String> bufferDaysJson = const Value.absent(),
                Value<String?> statusOverride = const Value.absent(),
                Value<String?> recurrenceRule = const Value.absent(),
                Value<String?> parentVersionId = const Value.absent(),
                Value<double?> estimatedCost = const Value.absent(),
                Value<String> currency = const Value.absent(),
                Value<double?> costAmount = const Value.absent(),
                Value<String> costCurrency = const Value.absent(),
                Value<String?> physicalLocation = const Value.absent(),
                Value<String> custodyStatus = const Value.absent(),
                Value<String?> custodyHolder = const Value.absent(),
                Value<int?> custodyGivenAt = const Value.absent(),
                Value<int?> custodyReturnDue = const Value.absent(),
                Value<String> customFieldsJson = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<int> isInbox = const Value.absent(),
                Value<String?> folderId = const Value.absent(),
                Value<int> isArchived = const Value.absent(),
                Value<int?> archivedAt = const Value.absent(),
                Value<String> physicalStatus = const Value.absent(),
                Value<String?> inventoryCode = const Value.absent(),
                Value<int?> retentionUntil = const Value.absent(),
                Value<int> isLocked = const Value.absent(),
                Value<int> isPinnedOffline = const Value.absent(),
                Value<String?> autoRoutedRuleId = const Value.absent(),
                Value<double?> routingConfidence = const Value.absent(),
                Value<int> routingConfirmed = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<String> fieldHlcsJson = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DocumentsCompanion(
                id: id,
                workspaceId: workspaceId,
                docType: docType,
                title: title,
                docNumber: docNumber,
                externalNumber: externalNumber,
                issuer: issuer,
                ownerName: ownerName,
                category: category,
                issueDate: issueDate,
                dueDate: dueDate,
                leadTimeDays: leadTimeDays,
                isPerpetual: isPerpetual,
                deadlineMode: deadlineMode,
                workdaysCount: workdaysCount,
                bufferDaysJson: bufferDaysJson,
                statusOverride: statusOverride,
                recurrenceRule: recurrenceRule,
                parentVersionId: parentVersionId,
                estimatedCost: estimatedCost,
                currency: currency,
                costAmount: costAmount,
                costCurrency: costCurrency,
                physicalLocation: physicalLocation,
                custodyStatus: custodyStatus,
                custodyHolder: custodyHolder,
                custodyGivenAt: custodyGivenAt,
                custodyReturnDue: custodyReturnDue,
                customFieldsJson: customFieldsJson,
                notes: notes,
                isInbox: isInbox,
                folderId: folderId,
                isArchived: isArchived,
                archivedAt: archivedAt,
                physicalStatus: physicalStatus,
                inventoryCode: inventoryCode,
                retentionUntil: retentionUntil,
                isLocked: isLocked,
                isPinnedOffline: isPinnedOffline,
                autoRoutedRuleId: autoRoutedRuleId,
                routingConfidence: routingConfidence,
                routingConfirmed: routingConfirmed,
                isDeleted: isDeleted,
                deletedAt: deletedAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                fieldHlcsJson: fieldHlcsJson,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String workspaceId,
                required String docType,
                required String title,
                Value<String?> docNumber = const Value.absent(),
                Value<String?> externalNumber = const Value.absent(),
                Value<String?> issuer = const Value.absent(),
                Value<String?> ownerName = const Value.absent(),
                Value<String?> category = const Value.absent(),
                Value<int?> issueDate = const Value.absent(),
                Value<int?> dueDate = const Value.absent(),
                Value<int> leadTimeDays = const Value.absent(),
                Value<int> isPerpetual = const Value.absent(),
                Value<String> deadlineMode = const Value.absent(),
                Value<int?> workdaysCount = const Value.absent(),
                Value<String> bufferDaysJson = const Value.absent(),
                Value<String?> statusOverride = const Value.absent(),
                Value<String?> recurrenceRule = const Value.absent(),
                Value<String?> parentVersionId = const Value.absent(),
                Value<double?> estimatedCost = const Value.absent(),
                Value<String> currency = const Value.absent(),
                Value<double?> costAmount = const Value.absent(),
                Value<String> costCurrency = const Value.absent(),
                Value<String?> physicalLocation = const Value.absent(),
                Value<String> custodyStatus = const Value.absent(),
                Value<String?> custodyHolder = const Value.absent(),
                Value<int?> custodyGivenAt = const Value.absent(),
                Value<int?> custodyReturnDue = const Value.absent(),
                Value<String> customFieldsJson = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<int> isInbox = const Value.absent(),
                Value<String?> folderId = const Value.absent(),
                Value<int> isArchived = const Value.absent(),
                Value<int?> archivedAt = const Value.absent(),
                Value<String> physicalStatus = const Value.absent(),
                Value<String?> inventoryCode = const Value.absent(),
                Value<int?> retentionUntil = const Value.absent(),
                Value<int> isLocked = const Value.absent(),
                Value<int> isPinnedOffline = const Value.absent(),
                Value<String?> autoRoutedRuleId = const Value.absent(),
                Value<double?> routingConfidence = const Value.absent(),
                Value<int> routingConfirmed = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                Value<String> fieldHlcsJson = const Value.absent(),
                required int createdAt,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => DocumentsCompanion.insert(
                id: id,
                workspaceId: workspaceId,
                docType: docType,
                title: title,
                docNumber: docNumber,
                externalNumber: externalNumber,
                issuer: issuer,
                ownerName: ownerName,
                category: category,
                issueDate: issueDate,
                dueDate: dueDate,
                leadTimeDays: leadTimeDays,
                isPerpetual: isPerpetual,
                deadlineMode: deadlineMode,
                workdaysCount: workdaysCount,
                bufferDaysJson: bufferDaysJson,
                statusOverride: statusOverride,
                recurrenceRule: recurrenceRule,
                parentVersionId: parentVersionId,
                estimatedCost: estimatedCost,
                currency: currency,
                costAmount: costAmount,
                costCurrency: costCurrency,
                physicalLocation: physicalLocation,
                custodyStatus: custodyStatus,
                custodyHolder: custodyHolder,
                custodyGivenAt: custodyGivenAt,
                custodyReturnDue: custodyReturnDue,
                customFieldsJson: customFieldsJson,
                notes: notes,
                isInbox: isInbox,
                folderId: folderId,
                isArchived: isArchived,
                archivedAt: archivedAt,
                physicalStatus: physicalStatus,
                inventoryCode: inventoryCode,
                retentionUntil: retentionUntil,
                isLocked: isLocked,
                isPinnedOffline: isPinnedOffline,
                autoRoutedRuleId: autoRoutedRuleId,
                routingConfidence: routingConfidence,
                routingConfirmed: routingConfirmed,
                isDeleted: isDeleted,
                deletedAt: deletedAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                fieldHlcsJson: fieldHlcsJson,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DocumentsTable, Document>(table),
                  $$DocumentsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                workspaceId = false,
                folderId = false,
                actionItemsRefs = false,
                attachmentsRefs = false,
                documentTagsRefs = false,
                dossierRequirementsRefs = false,
                auditEntriesRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (actionItemsRefs) db.actionItems,
                    if (attachmentsRefs) db.attachments,
                    if (documentTagsRefs) db.documentTags,
                    if (dossierRequirementsRefs) db.dossierRequirements,
                    if (auditEntriesRefs) db.auditEntries,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (workspaceId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.workspaceId,
                            referencedTable: $$DocumentsTableReferences
                                ._workspaceIdTable(db),
                            referencedColumn: $$DocumentsTableReferences
                                ._workspaceIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (folderId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.folderId,
                            referencedTable: $$DocumentsTableReferences
                                ._folderIdTable(db),
                            referencedColumn: $$DocumentsTableReferences
                                ._folderIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (actionItemsRefs)
                        await $_getPrefetchedDataByColumns<
                          Document,
                          $DocumentsTable,
                          ActionItem,
                          $ActionItemsTable
                        >(
                          currentTable: table,
                          referencedTable: $$DocumentsTableReferences
                              ._actionItemsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$DocumentsTableReferences(
                                db,
                                table,
                                p0,
                              ).actionItemsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'document_id',
                          typedResults: items,
                        ),
                      if (attachmentsRefs)
                        await $_getPrefetchedDataByColumns<
                          Document,
                          $DocumentsTable,
                          Attachment,
                          $AttachmentsTable
                        >(
                          currentTable: table,
                          referencedTable: $$DocumentsTableReferences
                              ._attachmentsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$DocumentsTableReferences(
                                db,
                                table,
                                p0,
                              ).attachmentsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'document_id',
                          typedResults: items,
                        ),
                      if (documentTagsRefs)
                        await $_getPrefetchedDataByColumns<
                          Document,
                          $DocumentsTable,
                          DocumentTag,
                          $DocumentTagsTable
                        >(
                          currentTable: table,
                          referencedTable: $$DocumentsTableReferences
                              ._documentTagsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$DocumentsTableReferences(
                                db,
                                table,
                                p0,
                              ).documentTagsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'document_id',
                          typedResults: items,
                        ),
                      if (dossierRequirementsRefs)
                        await $_getPrefetchedDataByColumns<
                          Document,
                          $DocumentsTable,
                          DossierRequirement,
                          $DossierRequirementsTable
                        >(
                          currentTable: table,
                          referencedTable: $$DocumentsTableReferences
                              ._dossierRequirementsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$DocumentsTableReferences(
                                db,
                                table,
                                p0,
                              ).dossierRequirementsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'linked_document_id',
                          typedResults: items,
                        ),
                      if (auditEntriesRefs)
                        await $_getPrefetchedDataByColumns<
                          Document,
                          $DocumentsTable,
                          AuditEntry,
                          $AuditEntriesTable
                        >(
                          currentTable: table,
                          referencedTable: $$DocumentsTableReferences
                              ._auditEntriesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$DocumentsTableReferences(
                                db,
                                table,
                                p0,
                              ).auditEntriesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'document_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$DocumentsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DocumentsTable,
      Document,
      $$DocumentsTableFilterComposer,
      $$DocumentsTableOrderingComposer,
      $$DocumentsTableAnnotationComposer,
      $$DocumentsTableCreateCompanionBuilder,
      $$DocumentsTableUpdateCompanionBuilder,
      (Document, $$DocumentsTableReferences),
      Document,
      PrefetchHooks Function({
        bool workspaceId,
        bool folderId,
        bool actionItemsRefs,
        bool attachmentsRefs,
        bool documentTagsRefs,
        bool dossierRequirementsRefs,
        bool auditEntriesRefs,
      })
    >;
typedef $$ActionItemsTableCreateCompanionBuilder =
    ActionItemsCompanion Function({
      required String id,
      required String documentId,
      Value<String?> itemNumber,
      required String description,
      Value<String?> assignee,
      Value<int?> originalDueDate,
      required int dueDate,
      Value<String> status,
      Value<int?> completedAt,
      Value<String?> notes,
      Value<int> sortOrder,
      Value<int> isDeleted,
      Value<int?> deletedAt,
      required String hlcUpdatedAt,
      required String originDeviceId,
      Value<String> fieldHlcsJson,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$ActionItemsTableUpdateCompanionBuilder =
    ActionItemsCompanion Function({
      Value<String> id,
      Value<String> documentId,
      Value<String?> itemNumber,
      Value<String> description,
      Value<String?> assignee,
      Value<int?> originalDueDate,
      Value<int> dueDate,
      Value<String> status,
      Value<int?> completedAt,
      Value<String?> notes,
      Value<int> sortOrder,
      Value<int> isDeleted,
      Value<int?> deletedAt,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<String> fieldHlcsJson,
      Value<int> updatedAt,
      Value<int> rowid,
    });

final class $$ActionItemsTableReferences
    extends BaseReferences<_$AppDatabase, $ActionItemsTable, ActionItem> {
  $$ActionItemsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $DocumentsTable _documentIdTable(_$AppDatabase db) =>
      db.documents.createAlias('action_items__document_id__documents__id');

  $$DocumentsTableProcessedTableManager get documentId {
    final $_column = $_itemColumn<String>('document_id')!;

    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_documentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$AttachmentsTable, List<Attachment>>
  _attachmentsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.attachments,
    aliasName: 'action_items__id__attachments__action_item_id',
  );

  $$AttachmentsTableProcessedTableManager get attachmentsRefs {
    final manager = $$AttachmentsTableTableManager(
      $_db,
      $_db.attachments,
    ).filter((f) => f.actionItemId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_attachmentsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ActionItemsTableFilterComposer
    extends Composer<_$AppDatabase, $ActionItemsTable> {
  $$ActionItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemNumber => $composableBuilder(
    column: $table.itemNumber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get assignee => $composableBuilder(
    column: $table.assignee,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get originalDueDate => $composableBuilder(
    column: $table.originalDueDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dueDate => $composableBuilder(
    column: $table.dueDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$DocumentsTableFilterComposer get documentId {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> attachmentsRefs(
    Expression<bool> Function($$AttachmentsTableFilterComposer f) f,
  ) {
    final $$AttachmentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.attachments,
      getReferencedColumn: (t) => t.actionItemId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableFilterComposer(
            $db: $db,
            $table: $db.attachments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ActionItemsTableOrderingComposer
    extends Composer<_$AppDatabase, $ActionItemsTable> {
  $$ActionItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemNumber => $composableBuilder(
    column: $table.itemNumber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get assignee => $composableBuilder(
    column: $table.assignee,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get originalDueDate => $composableBuilder(
    column: $table.originalDueDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dueDate => $composableBuilder(
    column: $table.dueDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$DocumentsTableOrderingComposer get documentId {
    final $$DocumentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableOrderingComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ActionItemsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ActionItemsTable> {
  $$ActionItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get itemNumber => $composableBuilder(
    column: $table.itemNumber,
    builder: (column) => column,
  );

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get assignee =>
      $composableBuilder(column: $table.assignee, builder: (column) => column);

  GeneratedColumn<int> get originalDueDate => $composableBuilder(
    column: $table.originalDueDate,
    builder: (column) => column,
  );

  GeneratedColumn<int> get dueDate =>
      $composableBuilder(column: $table.dueDate, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$DocumentsTableAnnotationComposer get documentId {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> attachmentsRefs<T extends Object>(
    Expression<T> Function($$AttachmentsTableAnnotationComposer a) f,
  ) {
    final $$AttachmentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.attachments,
      getReferencedColumn: (t) => t.actionItemId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableAnnotationComposer(
            $db: $db,
            $table: $db.attachments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ActionItemsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ActionItemsTable,
          ActionItem,
          $$ActionItemsTableFilterComposer,
          $$ActionItemsTableOrderingComposer,
          $$ActionItemsTableAnnotationComposer,
          $$ActionItemsTableCreateCompanionBuilder,
          $$ActionItemsTableUpdateCompanionBuilder,
          (ActionItem, $$ActionItemsTableReferences),
          ActionItem,
          PrefetchHooks Function({bool documentId, bool attachmentsRefs})
        > {
  $$ActionItemsTableTableManager(_$AppDatabase db, $ActionItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ActionItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ActionItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ActionItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> documentId = const Value.absent(),
                Value<String?> itemNumber = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String?> assignee = const Value.absent(),
                Value<int?> originalDueDate = const Value.absent(),
                Value<int> dueDate = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int?> completedAt = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<String> fieldHlcsJson = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ActionItemsCompanion(
                id: id,
                documentId: documentId,
                itemNumber: itemNumber,
                description: description,
                assignee: assignee,
                originalDueDate: originalDueDate,
                dueDate: dueDate,
                status: status,
                completedAt: completedAt,
                notes: notes,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                deletedAt: deletedAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                fieldHlcsJson: fieldHlcsJson,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String documentId,
                Value<String?> itemNumber = const Value.absent(),
                required String description,
                Value<String?> assignee = const Value.absent(),
                Value<int?> originalDueDate = const Value.absent(),
                required int dueDate,
                Value<String> status = const Value.absent(),
                Value<int?> completedAt = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                Value<String> fieldHlcsJson = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => ActionItemsCompanion.insert(
                id: id,
                documentId: documentId,
                itemNumber: itemNumber,
                description: description,
                assignee: assignee,
                originalDueDate: originalDueDate,
                dueDate: dueDate,
                status: status,
                completedAt: completedAt,
                notes: notes,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                deletedAt: deletedAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                fieldHlcsJson: fieldHlcsJson,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ActionItemsTable, ActionItem>(table),
                  $$ActionItemsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({documentId = false, attachmentsRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (attachmentsRefs) db.attachments,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (documentId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.documentId,
                            referencedTable: $$ActionItemsTableReferences
                                ._documentIdTable(db),
                            referencedColumn: $$ActionItemsTableReferences
                                ._documentIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (attachmentsRefs)
                        await $_getPrefetchedDataByColumns<
                          ActionItem,
                          $ActionItemsTable,
                          Attachment,
                          $AttachmentsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ActionItemsTableReferences
                              ._attachmentsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ActionItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).attachmentsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'action_item_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$ActionItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ActionItemsTable,
      ActionItem,
      $$ActionItemsTableFilterComposer,
      $$ActionItemsTableOrderingComposer,
      $$ActionItemsTableAnnotationComposer,
      $$ActionItemsTableCreateCompanionBuilder,
      $$ActionItemsTableUpdateCompanionBuilder,
      (ActionItem, $$ActionItemsTableReferences),
      ActionItem,
      PrefetchHooks Function({bool documentId, bool attachmentsRefs})
    >;
typedef $$AttachmentsTableCreateCompanionBuilder =
    AttachmentsCompanion Function({
      required String id,
      required String documentId,
      Value<String?> actionItemId,
      Value<String> role,
      Value<String?> parentAttachmentId,
      required String originalFilename,
      required String mimeType,
      required int sizeBytes,
      Value<int> pageCount,
      required String blobUuid,
      Value<String?> thumbBlobUuid,
      Value<String?> thumbNonceB64,
      required String nonceB64,
      required String sha256Hash,
      Value<String> localState,
      Value<int> isCachedLocally,
      Value<int> syncedToPrimary,
      Value<int?> lastAccessedAt,
      Value<String> ocrStatus,
      Value<int?> ocrQualityScore,
      Value<Uint8List?> ocrTextGz,
      Value<int> sortOrder,
      Value<int> isDeleted,
      Value<int?> deletedAt,
      required String hlcUpdatedAt,
      required String originDeviceId,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$AttachmentsTableUpdateCompanionBuilder =
    AttachmentsCompanion Function({
      Value<String> id,
      Value<String> documentId,
      Value<String?> actionItemId,
      Value<String> role,
      Value<String?> parentAttachmentId,
      Value<String> originalFilename,
      Value<String> mimeType,
      Value<int> sizeBytes,
      Value<int> pageCount,
      Value<String> blobUuid,
      Value<String?> thumbBlobUuid,
      Value<String?> thumbNonceB64,
      Value<String> nonceB64,
      Value<String> sha256Hash,
      Value<String> localState,
      Value<int> isCachedLocally,
      Value<int> syncedToPrimary,
      Value<int?> lastAccessedAt,
      Value<String> ocrStatus,
      Value<int?> ocrQualityScore,
      Value<Uint8List?> ocrTextGz,
      Value<int> sortOrder,
      Value<int> isDeleted,
      Value<int?> deletedAt,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> createdAt,
      Value<int> rowid,
    });

final class $$AttachmentsTableReferences
    extends BaseReferences<_$AppDatabase, $AttachmentsTable, Attachment> {
  $$AttachmentsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $DocumentsTable _documentIdTable(_$AppDatabase db) =>
      db.documents.createAlias('attachments__document_id__documents__id');

  $$DocumentsTableProcessedTableManager get documentId {
    final $_column = $_itemColumn<String>('document_id')!;

    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_documentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ActionItemsTable _actionItemIdTable(_$AppDatabase db) => db
      .actionItems
      .createAlias('attachments__action_item_id__action_items__id');

  $$ActionItemsTableProcessedTableManager? get actionItemId {
    final $_column = $_itemColumn<String>('action_item_id');
    if ($_column == null) return null;
    final manager = $$ActionItemsTableTableManager(
      $_db,
      $_db.actionItems,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_actionItemIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $AttachmentsTable _parentAttachmentIdTable(_$AppDatabase db) => db
      .attachments
      .createAlias('attachments__parent_attachment_id__attachments__id');

  $$AttachmentsTableProcessedTableManager? get parentAttachmentId {
    final $_column = $_itemColumn<String>('parent_attachment_id');
    if ($_column == null) return null;
    final manager = $$AttachmentsTableTableManager(
      $_db,
      $_db.attachments,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_parentAttachmentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$AttachmentsTableFilterComposer
    extends Composer<_$AppDatabase, $AttachmentsTable> {
  $$AttachmentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originalFilename => $composableBuilder(
    column: $table.originalFilename,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pageCount => $composableBuilder(
    column: $table.pageCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get blobUuid => $composableBuilder(
    column: $table.blobUuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get thumbBlobUuid => $composableBuilder(
    column: $table.thumbBlobUuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get thumbNonceB64 => $composableBuilder(
    column: $table.thumbNonceB64,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nonceB64 => $composableBuilder(
    column: $table.nonceB64,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sha256Hash => $composableBuilder(
    column: $table.sha256Hash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localState => $composableBuilder(
    column: $table.localState,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isCachedLocally => $composableBuilder(
    column: $table.isCachedLocally,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedToPrimary => $composableBuilder(
    column: $table.syncedToPrimary,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastAccessedAt => $composableBuilder(
    column: $table.lastAccessedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ocrStatus => $composableBuilder(
    column: $table.ocrStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get ocrQualityScore => $composableBuilder(
    column: $table.ocrQualityScore,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get ocrTextGz => $composableBuilder(
    column: $table.ocrTextGz,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$DocumentsTableFilterComposer get documentId {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ActionItemsTableFilterComposer get actionItemId {
    final $$ActionItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.actionItemId,
      referencedTable: $db.actionItems,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ActionItemsTableFilterComposer(
            $db: $db,
            $table: $db.actionItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$AttachmentsTableFilterComposer get parentAttachmentId {
    final $$AttachmentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentAttachmentId,
      referencedTable: $db.attachments,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableFilterComposer(
            $db: $db,
            $table: $db.attachments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AttachmentsTableOrderingComposer
    extends Composer<_$AppDatabase, $AttachmentsTable> {
  $$AttachmentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originalFilename => $composableBuilder(
    column: $table.originalFilename,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pageCount => $composableBuilder(
    column: $table.pageCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get blobUuid => $composableBuilder(
    column: $table.blobUuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get thumbBlobUuid => $composableBuilder(
    column: $table.thumbBlobUuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get thumbNonceB64 => $composableBuilder(
    column: $table.thumbNonceB64,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nonceB64 => $composableBuilder(
    column: $table.nonceB64,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sha256Hash => $composableBuilder(
    column: $table.sha256Hash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localState => $composableBuilder(
    column: $table.localState,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isCachedLocally => $composableBuilder(
    column: $table.isCachedLocally,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedToPrimary => $composableBuilder(
    column: $table.syncedToPrimary,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastAccessedAt => $composableBuilder(
    column: $table.lastAccessedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ocrStatus => $composableBuilder(
    column: $table.ocrStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get ocrQualityScore => $composableBuilder(
    column: $table.ocrQualityScore,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get ocrTextGz => $composableBuilder(
    column: $table.ocrTextGz,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$DocumentsTableOrderingComposer get documentId {
    final $$DocumentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableOrderingComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ActionItemsTableOrderingComposer get actionItemId {
    final $$ActionItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.actionItemId,
      referencedTable: $db.actionItems,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ActionItemsTableOrderingComposer(
            $db: $db,
            $table: $db.actionItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$AttachmentsTableOrderingComposer get parentAttachmentId {
    final $$AttachmentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentAttachmentId,
      referencedTable: $db.attachments,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableOrderingComposer(
            $db: $db,
            $table: $db.attachments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AttachmentsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AttachmentsTable> {
  $$AttachmentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<String> get originalFilename => $composableBuilder(
    column: $table.originalFilename,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => column);

  GeneratedColumn<int> get pageCount =>
      $composableBuilder(column: $table.pageCount, builder: (column) => column);

  GeneratedColumn<String> get blobUuid =>
      $composableBuilder(column: $table.blobUuid, builder: (column) => column);

  GeneratedColumn<String> get thumbBlobUuid => $composableBuilder(
    column: $table.thumbBlobUuid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get thumbNonceB64 => $composableBuilder(
    column: $table.thumbNonceB64,
    builder: (column) => column,
  );

  GeneratedColumn<String> get nonceB64 =>
      $composableBuilder(column: $table.nonceB64, builder: (column) => column);

  GeneratedColumn<String> get sha256Hash => $composableBuilder(
    column: $table.sha256Hash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get localState => $composableBuilder(
    column: $table.localState,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isCachedLocally => $composableBuilder(
    column: $table.isCachedLocally,
    builder: (column) => column,
  );

  GeneratedColumn<int> get syncedToPrimary => $composableBuilder(
    column: $table.syncedToPrimary,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastAccessedAt => $composableBuilder(
    column: $table.lastAccessedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get ocrStatus =>
      $composableBuilder(column: $table.ocrStatus, builder: (column) => column);

  GeneratedColumn<int> get ocrQualityScore => $composableBuilder(
    column: $table.ocrQualityScore,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get ocrTextGz =>
      $composableBuilder(column: $table.ocrTextGz, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$DocumentsTableAnnotationComposer get documentId {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ActionItemsTableAnnotationComposer get actionItemId {
    final $$ActionItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.actionItemId,
      referencedTable: $db.actionItems,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ActionItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.actionItems,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$AttachmentsTableAnnotationComposer get parentAttachmentId {
    final $$AttachmentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentAttachmentId,
      referencedTable: $db.attachments,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AttachmentsTableAnnotationComposer(
            $db: $db,
            $table: $db.attachments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AttachmentsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AttachmentsTable,
          Attachment,
          $$AttachmentsTableFilterComposer,
          $$AttachmentsTableOrderingComposer,
          $$AttachmentsTableAnnotationComposer,
          $$AttachmentsTableCreateCompanionBuilder,
          $$AttachmentsTableUpdateCompanionBuilder,
          (Attachment, $$AttachmentsTableReferences),
          Attachment,
          PrefetchHooks Function({
            bool documentId,
            bool actionItemId,
            bool parentAttachmentId,
          })
        > {
  $$AttachmentsTableTableManager(_$AppDatabase db, $AttachmentsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AttachmentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AttachmentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AttachmentsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> documentId = const Value.absent(),
                Value<String?> actionItemId = const Value.absent(),
                Value<String> role = const Value.absent(),
                Value<String?> parentAttachmentId = const Value.absent(),
                Value<String> originalFilename = const Value.absent(),
                Value<String> mimeType = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<int> pageCount = const Value.absent(),
                Value<String> blobUuid = const Value.absent(),
                Value<String?> thumbBlobUuid = const Value.absent(),
                Value<String?> thumbNonceB64 = const Value.absent(),
                Value<String> nonceB64 = const Value.absent(),
                Value<String> sha256Hash = const Value.absent(),
                Value<String> localState = const Value.absent(),
                Value<int> isCachedLocally = const Value.absent(),
                Value<int> syncedToPrimary = const Value.absent(),
                Value<int?> lastAccessedAt = const Value.absent(),
                Value<String> ocrStatus = const Value.absent(),
                Value<int?> ocrQualityScore = const Value.absent(),
                Value<Uint8List?> ocrTextGz = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AttachmentsCompanion(
                id: id,
                documentId: documentId,
                actionItemId: actionItemId,
                role: role,
                parentAttachmentId: parentAttachmentId,
                originalFilename: originalFilename,
                mimeType: mimeType,
                sizeBytes: sizeBytes,
                pageCount: pageCount,
                blobUuid: blobUuid,
                thumbBlobUuid: thumbBlobUuid,
                thumbNonceB64: thumbNonceB64,
                nonceB64: nonceB64,
                sha256Hash: sha256Hash,
                localState: localState,
                isCachedLocally: isCachedLocally,
                syncedToPrimary: syncedToPrimary,
                lastAccessedAt: lastAccessedAt,
                ocrStatus: ocrStatus,
                ocrQualityScore: ocrQualityScore,
                ocrTextGz: ocrTextGz,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                deletedAt: deletedAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String documentId,
                Value<String?> actionItemId = const Value.absent(),
                Value<String> role = const Value.absent(),
                Value<String?> parentAttachmentId = const Value.absent(),
                required String originalFilename,
                required String mimeType,
                required int sizeBytes,
                Value<int> pageCount = const Value.absent(),
                required String blobUuid,
                Value<String?> thumbBlobUuid = const Value.absent(),
                Value<String?> thumbNonceB64 = const Value.absent(),
                required String nonceB64,
                required String sha256Hash,
                Value<String> localState = const Value.absent(),
                Value<int> isCachedLocally = const Value.absent(),
                Value<int> syncedToPrimary = const Value.absent(),
                Value<int?> lastAccessedAt = const Value.absent(),
                Value<String> ocrStatus = const Value.absent(),
                Value<int?> ocrQualityScore = const Value.absent(),
                Value<Uint8List?> ocrTextGz = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => AttachmentsCompanion.insert(
                id: id,
                documentId: documentId,
                actionItemId: actionItemId,
                role: role,
                parentAttachmentId: parentAttachmentId,
                originalFilename: originalFilename,
                mimeType: mimeType,
                sizeBytes: sizeBytes,
                pageCount: pageCount,
                blobUuid: blobUuid,
                thumbBlobUuid: thumbBlobUuid,
                thumbNonceB64: thumbNonceB64,
                nonceB64: nonceB64,
                sha256Hash: sha256Hash,
                localState: localState,
                isCachedLocally: isCachedLocally,
                syncedToPrimary: syncedToPrimary,
                lastAccessedAt: lastAccessedAt,
                ocrStatus: ocrStatus,
                ocrQualityScore: ocrQualityScore,
                ocrTextGz: ocrTextGz,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                deletedAt: deletedAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AttachmentsTable, Attachment>(table),
                  $$AttachmentsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                documentId = false,
                actionItemId = false,
                parentAttachmentId = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (documentId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.documentId,
                            referencedTable: $$AttachmentsTableReferences
                                ._documentIdTable(db),
                            referencedColumn: $$AttachmentsTableReferences
                                ._documentIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (actionItemId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.actionItemId,
                            referencedTable: $$AttachmentsTableReferences
                                ._actionItemIdTable(db),
                            referencedColumn: $$AttachmentsTableReferences
                                ._actionItemIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (parentAttachmentId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.parentAttachmentId,
                            referencedTable: $$AttachmentsTableReferences
                                ._parentAttachmentIdTable(db),
                            referencedColumn: $$AttachmentsTableReferences
                                ._parentAttachmentIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [];
                  },
                );
              },
        ),
      );
}

typedef $$AttachmentsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AttachmentsTable,
      Attachment,
      $$AttachmentsTableFilterComposer,
      $$AttachmentsTableOrderingComposer,
      $$AttachmentsTableAnnotationComposer,
      $$AttachmentsTableCreateCompanionBuilder,
      $$AttachmentsTableUpdateCompanionBuilder,
      (Attachment, $$AttachmentsTableReferences),
      Attachment,
      PrefetchHooks Function({
        bool documentId,
        bool actionItemId,
        bool parentAttachmentId,
      })
    >;
typedef $$TagsTableCreateCompanionBuilder = TagsCompanion Function({
  required String id,
  required String name,
  Value<String?> colorHex,
  Value<int> isDeleted,
  required String hlcUpdatedAt,
  required String originDeviceId,
  Value<int> rowid,
});
typedef $$TagsTableUpdateCompanionBuilder = TagsCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String?> colorHex,
  Value<int> isDeleted,
  Value<String> hlcUpdatedAt,
  Value<String> originDeviceId,
  Value<int> rowid,
});

final class $$TagsTableReferences
    extends BaseReferences<_$AppDatabase, $TagsTable, Tag> {
  $$TagsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$DocumentTagsTable, List<DocumentTag>>
  _documentTagsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.documentTags,
    aliasName: 'tags__id__document_tags__tag_id',
  );

  $$DocumentTagsTableProcessedTableManager get documentTagsRefs {
    final manager = $$DocumentTagsTableTableManager(
      $_db,
      $_db.documentTags,
    ).filter((f) => f.tagId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_documentTagsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$TagsTableFilterComposer extends Composer<_$AppDatabase, $TagsTable> {
  $$TagsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get colorHex => $composableBuilder(
    column: $table.colorHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> documentTagsRefs(
    Expression<bool> Function($$DocumentTagsTableFilterComposer f) f,
  ) {
    final $$DocumentTagsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.documentTags,
      getReferencedColumn: (t) => t.tagId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentTagsTableFilterComposer(
            $db: $db,
            $table: $db.documentTags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$TagsTableOrderingComposer extends Composer<_$AppDatabase, $TagsTable> {
  $$TagsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get colorHex => $composableBuilder(
    column: $table.colorHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TagsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TagsTable> {
  $$TagsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get colorHex =>
      $composableBuilder(column: $table.colorHex, builder: (column) => column);

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  Expression<T> documentTagsRefs<T extends Object>(
    Expression<T> Function($$DocumentTagsTableAnnotationComposer a) f,
  ) {
    final $$DocumentTagsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.documentTags,
      getReferencedColumn: (t) => t.tagId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentTagsTableAnnotationComposer(
            $db: $db,
            $table: $db.documentTags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$TagsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TagsTable,
          Tag,
          $$TagsTableFilterComposer,
          $$TagsTableOrderingComposer,
          $$TagsTableAnnotationComposer,
          $$TagsTableCreateCompanionBuilder,
          $$TagsTableUpdateCompanionBuilder,
          (Tag, $$TagsTableReferences),
          Tag,
          PrefetchHooks Function({bool documentTagsRefs})
        > {
  $$TagsTableTableManager(_$AppDatabase db, $TagsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TagsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TagsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TagsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> colorHex = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TagsCompanion(
                id: id,
                name: name,
                colorHex: colorHex,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                Value<String?> colorHex = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                Value<int> rowid = const Value.absent(),
              }) => TagsCompanion.insert(
                id: id,
                name: name,
                colorHex: colorHex,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TagsTable, Tag>(table),
                  $$TagsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({documentTagsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (documentTagsRefs) db.documentTags],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (documentTagsRefs)
                    await $_getPrefetchedDataByColumns<
                      Tag,
                      $TagsTable,
                      DocumentTag,
                      $DocumentTagsTable
                    >(
                      currentTable: table,
                      referencedTable: $$TagsTableReferences
                          ._documentTagsRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$TagsTableReferences(db, table, p0).documentTagsRefs,
                      currentColumn: 'id',
                      referencedColumn: 'tag_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$TagsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TagsTable,
      Tag,
      $$TagsTableFilterComposer,
      $$TagsTableOrderingComposer,
      $$TagsTableAnnotationComposer,
      $$TagsTableCreateCompanionBuilder,
      $$TagsTableUpdateCompanionBuilder,
      (Tag, $$TagsTableReferences),
      Tag,
      PrefetchHooks Function({bool documentTagsRefs})
    >;
typedef $$DocumentTagsTableCreateCompanionBuilder =
    DocumentTagsCompanion Function({
      required String documentId,
      required String tagId,
      Value<int> isDeleted,
      required String hlcUpdatedAt,
      Value<int> rowid,
    });
typedef $$DocumentTagsTableUpdateCompanionBuilder =
    DocumentTagsCompanion Function({
      Value<String> documentId,
      Value<String> tagId,
      Value<int> isDeleted,
      Value<String> hlcUpdatedAt,
      Value<int> rowid,
    });

final class $$DocumentTagsTableReferences
    extends BaseReferences<_$AppDatabase, $DocumentTagsTable, DocumentTag> {
  $$DocumentTagsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $DocumentsTable _documentIdTable(_$AppDatabase db) =>
      db.documents.createAlias('document_tags__document_id__documents__id');

  $$DocumentsTableProcessedTableManager get documentId {
    final $_column = $_itemColumn<String>('document_id')!;

    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_documentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $TagsTable _tagIdTable(_$AppDatabase db) =>
      db.tags.createAlias('document_tags__tag_id__tags__id');

  $$TagsTableProcessedTableManager get tagId {
    final $_column = $_itemColumn<String>('tag_id')!;

    final manager = $$TagsTableTableManager(
      $_db,
      $_db.tags,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_tagIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$DocumentTagsTableFilterComposer
    extends Composer<_$AppDatabase, $DocumentTagsTable> {
  $$DocumentTagsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$DocumentsTableFilterComposer get documentId {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$TagsTableFilterComposer get tagId {
    final $$TagsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.tagId,
      referencedTable: $db.tags,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TagsTableFilterComposer(
            $db: $db,
            $table: $db.tags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DocumentTagsTableOrderingComposer
    extends Composer<_$AppDatabase, $DocumentTagsTable> {
  $$DocumentTagsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$DocumentsTableOrderingComposer get documentId {
    final $$DocumentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableOrderingComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$TagsTableOrderingComposer get tagId {
    final $$TagsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.tagId,
      referencedTable: $db.tags,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TagsTableOrderingComposer(
            $db: $db,
            $table: $db.tags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DocumentTagsTableAnnotationComposer
    extends Composer<_$AppDatabase, $DocumentTagsTable> {
  $$DocumentTagsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  $$DocumentsTableAnnotationComposer get documentId {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$TagsTableAnnotationComposer get tagId {
    final $$TagsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.tagId,
      referencedTable: $db.tags,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TagsTableAnnotationComposer(
            $db: $db,
            $table: $db.tags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DocumentTagsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DocumentTagsTable,
          DocumentTag,
          $$DocumentTagsTableFilterComposer,
          $$DocumentTagsTableOrderingComposer,
          $$DocumentTagsTableAnnotationComposer,
          $$DocumentTagsTableCreateCompanionBuilder,
          $$DocumentTagsTableUpdateCompanionBuilder,
          (DocumentTag, $$DocumentTagsTableReferences),
          DocumentTag,
          PrefetchHooks Function({bool documentId, bool tagId})
        > {
  $$DocumentTagsTableTableManager(_$AppDatabase db, $DocumentTagsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DocumentTagsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DocumentTagsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DocumentTagsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> documentId = const Value.absent(),
                Value<String> tagId = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DocumentTagsCompanion(
                documentId: documentId,
                tagId: tagId,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String documentId,
                required String tagId,
                Value<int> isDeleted = const Value.absent(),
                required String hlcUpdatedAt,
                Value<int> rowid = const Value.absent(),
              }) => DocumentTagsCompanion.insert(
                documentId: documentId,
                tagId: tagId,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DocumentTagsTable, DocumentTag>(table),
                  $$DocumentTagsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({documentId = false, tagId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (documentId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.documentId,
                        referencedTable: $$DocumentTagsTableReferences
                            ._documentIdTable(db),
                        referencedColumn: $$DocumentTagsTableReferences
                            ._documentIdTable(db)
                            .id,
                      ) as T;
                    }
                    if (tagId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.tagId,
                        referencedTable: $$DocumentTagsTableReferences
                            ._tagIdTable(db),
                        referencedColumn: $$DocumentTagsTableReferences
                            ._tagIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$DocumentTagsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DocumentTagsTable,
      DocumentTag,
      $$DocumentTagsTableFilterComposer,
      $$DocumentTagsTableOrderingComposer,
      $$DocumentTagsTableAnnotationComposer,
      $$DocumentTagsTableCreateCompanionBuilder,
      $$DocumentTagsTableUpdateCompanionBuilder,
      (DocumentTag, $$DocumentTagsTableReferences),
      DocumentTag,
      PrefetchHooks Function({bool documentId, bool tagId})
    >;
typedef $$DocumentLinksTableCreateCompanionBuilder =
    DocumentLinksCompanion Function({
      required String id,
      required String sourceDocId,
      required String targetDocId,
      required String linkType,
      Value<int> isDeleted,
      required String hlcUpdatedAt,
      required String originDeviceId,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$DocumentLinksTableUpdateCompanionBuilder =
    DocumentLinksCompanion Function({
      Value<String> id,
      Value<String> sourceDocId,
      Value<String> targetDocId,
      Value<String> linkType,
      Value<int> isDeleted,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> createdAt,
      Value<int> rowid,
    });

final class $$DocumentLinksTableReferences
    extends BaseReferences<_$AppDatabase, $DocumentLinksTable, DocumentLink> {
  $$DocumentLinksTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $DocumentsTable _sourceDocIdTable(_$AppDatabase db) =>
      db.documents.createAlias('document_links__source_doc_id__documents__id');

  $$DocumentsTableProcessedTableManager get sourceDocId {
    final $_column = $_itemColumn<String>('source_doc_id')!;

    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_sourceDocIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $DocumentsTable _targetDocIdTable(_$AppDatabase db) =>
      db.documents.createAlias('document_links__target_doc_id__documents__id');

  $$DocumentsTableProcessedTableManager get targetDocId {
    final $_column = $_itemColumn<String>('target_doc_id')!;

    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_targetDocIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$DocumentLinksTableFilterComposer
    extends Composer<_$AppDatabase, $DocumentLinksTable> {
  $$DocumentLinksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get linkType => $composableBuilder(
    column: $table.linkType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$DocumentsTableFilterComposer get sourceDocId {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sourceDocId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$DocumentsTableFilterComposer get targetDocId {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetDocId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DocumentLinksTableOrderingComposer
    extends Composer<_$AppDatabase, $DocumentLinksTable> {
  $$DocumentLinksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get linkType => $composableBuilder(
    column: $table.linkType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$DocumentsTableOrderingComposer get sourceDocId {
    final $$DocumentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sourceDocId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableOrderingComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$DocumentsTableOrderingComposer get targetDocId {
    final $$DocumentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetDocId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableOrderingComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DocumentLinksTableAnnotationComposer
    extends Composer<_$AppDatabase, $DocumentLinksTable> {
  $$DocumentLinksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get linkType =>
      $composableBuilder(column: $table.linkType, builder: (column) => column);

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$DocumentsTableAnnotationComposer get sourceDocId {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sourceDocId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$DocumentsTableAnnotationComposer get targetDocId {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetDocId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DocumentLinksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DocumentLinksTable,
          DocumentLink,
          $$DocumentLinksTableFilterComposer,
          $$DocumentLinksTableOrderingComposer,
          $$DocumentLinksTableAnnotationComposer,
          $$DocumentLinksTableCreateCompanionBuilder,
          $$DocumentLinksTableUpdateCompanionBuilder,
          (DocumentLink, $$DocumentLinksTableReferences),
          DocumentLink,
          PrefetchHooks Function({bool sourceDocId, bool targetDocId})
        > {
  $$DocumentLinksTableTableManager(_$AppDatabase db, $DocumentLinksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DocumentLinksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DocumentLinksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DocumentLinksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> sourceDocId = const Value.absent(),
                Value<String> targetDocId = const Value.absent(),
                Value<String> linkType = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DocumentLinksCompanion(
                id: id,
                sourceDocId: sourceDocId,
                targetDocId: targetDocId,
                linkType: linkType,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String sourceDocId,
                required String targetDocId,
                required String linkType,
                Value<int> isDeleted = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => DocumentLinksCompanion.insert(
                id: id,
                sourceDocId: sourceDocId,
                targetDocId: targetDocId,
                linkType: linkType,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DocumentLinksTable, DocumentLink>(table),
                  $$DocumentLinksTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({sourceDocId = false, targetDocId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (sourceDocId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.sourceDocId,
                        referencedTable: $$DocumentLinksTableReferences
                            ._sourceDocIdTable(db),
                        referencedColumn: $$DocumentLinksTableReferences
                            ._sourceDocIdTable(db)
                            .id,
                      ) as T;
                    }
                    if (targetDocId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.targetDocId,
                        referencedTable: $$DocumentLinksTableReferences
                            ._targetDocIdTable(db),
                        referencedColumn: $$DocumentLinksTableReferences
                            ._targetDocIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$DocumentLinksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DocumentLinksTable,
      DocumentLink,
      $$DocumentLinksTableFilterComposer,
      $$DocumentLinksTableOrderingComposer,
      $$DocumentLinksTableAnnotationComposer,
      $$DocumentLinksTableCreateCompanionBuilder,
      $$DocumentLinksTableUpdateCompanionBuilder,
      (DocumentLink, $$DocumentLinksTableReferences),
      DocumentLink,
      PrefetchHooks Function({bool sourceDocId, bool targetDocId})
    >;
typedef $$DossiersTableCreateCompanionBuilder = DossiersCompanion Function({
  required String id,
  required String workspaceId,
  required String name,
  Value<String?> description,
  Value<String?> ownerFilter,
  Value<int> isPinned,
  Value<int> isDeleted,
  Value<int?> deletedAt,
  required String hlcUpdatedAt,
  required String originDeviceId,
  Value<String> fieldHlcsJson,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$DossiersTableUpdateCompanionBuilder = DossiersCompanion Function({
  Value<String> id,
  Value<String> workspaceId,
  Value<String> name,
  Value<String?> description,
  Value<String?> ownerFilter,
  Value<int> isPinned,
  Value<int> isDeleted,
  Value<int?> deletedAt,
  Value<String> hlcUpdatedAt,
  Value<String> originDeviceId,
  Value<String> fieldHlcsJson,
  Value<int> updatedAt,
  Value<int> rowid,
});

final class $$DossiersTableReferences
    extends BaseReferences<_$AppDatabase, $DossiersTable, Dossier> {
  $$DossiersTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $WorkspacesTable _workspaceIdTable(_$AppDatabase db) =>
      db.workspaces.createAlias('dossiers__workspace_id__workspaces__id');

  $$WorkspacesTableProcessedTableManager get workspaceId {
    final $_column = $_itemColumn<String>('workspace_id')!;

    final manager = $$WorkspacesTableTableManager(
      $_db,
      $_db.workspaces,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_workspaceIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<
    $DossierRequirementsTable,
    List<DossierRequirement>
  >
  _dossierRequirementsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.dossierRequirements,
        aliasName: 'dossiers__id__dossier_requirements__dossier_id',
      );

  $$DossierRequirementsTableProcessedTableManager get dossierRequirementsRefs {
    final manager = $$DossierRequirementsTableTableManager(
      $_db,
      $_db.dossierRequirements,
    ).filter((f) => f.dossierId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _dossierRequirementsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$DossiersTableFilterComposer
    extends Composer<_$AppDatabase, $DossiersTable> {
  $$DossiersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerFilter => $composableBuilder(
    column: $table.ownerFilter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$WorkspacesTableFilterComposer get workspaceId {
    final $$WorkspacesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableFilterComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> dossierRequirementsRefs(
    Expression<bool> Function($$DossierRequirementsTableFilterComposer f) f,
  ) {
    final $$DossierRequirementsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.dossierRequirements,
      getReferencedColumn: (t) => t.dossierId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DossierRequirementsTableFilterComposer(
            $db: $db,
            $table: $db.dossierRequirements,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$DossiersTableOrderingComposer
    extends Composer<_$AppDatabase, $DossiersTable> {
  $$DossiersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerFilter => $composableBuilder(
    column: $table.ownerFilter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$WorkspacesTableOrderingComposer get workspaceId {
    final $$WorkspacesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableOrderingComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DossiersTableAnnotationComposer
    extends Composer<_$AppDatabase, $DossiersTable> {
  $$DossiersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get ownerFilter => $composableBuilder(
    column: $table.ownerFilter,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isPinned =>
      $composableBuilder(column: $table.isPinned, builder: (column) => column);

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fieldHlcsJson => $composableBuilder(
    column: $table.fieldHlcsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$WorkspacesTableAnnotationComposer get workspaceId {
    final $$WorkspacesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableAnnotationComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> dossierRequirementsRefs<T extends Object>(
    Expression<T> Function($$DossierRequirementsTableAnnotationComposer a) f,
  ) {
    final $$DossierRequirementsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.dossierRequirements,
          getReferencedColumn: (t) => t.dossierId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$DossierRequirementsTableAnnotationComposer(
                $db: $db,
                $table: $db.dossierRequirements,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$DossiersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DossiersTable,
          Dossier,
          $$DossiersTableFilterComposer,
          $$DossiersTableOrderingComposer,
          $$DossiersTableAnnotationComposer,
          $$DossiersTableCreateCompanionBuilder,
          $$DossiersTableUpdateCompanionBuilder,
          (Dossier, $$DossiersTableReferences),
          Dossier,
          PrefetchHooks Function({
            bool workspaceId,
            bool dossierRequirementsRefs,
          })
        > {
  $$DossiersTableTableManager(_$AppDatabase db, $DossiersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DossiersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DossiersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DossiersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> workspaceId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> description = const Value.absent(),
                Value<String?> ownerFilter = const Value.absent(),
                Value<int> isPinned = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<String> fieldHlcsJson = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DossiersCompanion(
                id: id,
                workspaceId: workspaceId,
                name: name,
                description: description,
                ownerFilter: ownerFilter,
                isPinned: isPinned,
                isDeleted: isDeleted,
                deletedAt: deletedAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                fieldHlcsJson: fieldHlcsJson,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String workspaceId,
                required String name,
                Value<String?> description = const Value.absent(),
                Value<String?> ownerFilter = const Value.absent(),
                Value<int> isPinned = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                Value<String> fieldHlcsJson = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => DossiersCompanion.insert(
                id: id,
                workspaceId: workspaceId,
                name: name,
                description: description,
                ownerFilter: ownerFilter,
                isPinned: isPinned,
                isDeleted: isDeleted,
                deletedAt: deletedAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                fieldHlcsJson: fieldHlcsJson,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DossiersTable, Dossier>(table),
                  $$DossiersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({workspaceId = false, dossierRequirementsRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (dossierRequirementsRefs) db.dossierRequirements,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (workspaceId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.workspaceId,
                            referencedTable: $$DossiersTableReferences
                                ._workspaceIdTable(db),
                            referencedColumn: $$DossiersTableReferences
                                ._workspaceIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (dossierRequirementsRefs)
                        await $_getPrefetchedDataByColumns<
                          Dossier,
                          $DossiersTable,
                          DossierRequirement,
                          $DossierRequirementsTable
                        >(
                          currentTable: table,
                          referencedTable: $$DossiersTableReferences
                              ._dossierRequirementsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$DossiersTableReferences(
                                db,
                                table,
                                p0,
                              ).dossierRequirementsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'dossier_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$DossiersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DossiersTable,
      Dossier,
      $$DossiersTableFilterComposer,
      $$DossiersTableOrderingComposer,
      $$DossiersTableAnnotationComposer,
      $$DossiersTableCreateCompanionBuilder,
      $$DossiersTableUpdateCompanionBuilder,
      (Dossier, $$DossiersTableReferences),
      Dossier,
      PrefetchHooks Function({bool workspaceId, bool dossierRequirementsRefs})
    >;
typedef $$DossierRequirementsTableCreateCompanionBuilder =
    DossierRequirementsCompanion Function({
      required String id,
      required String dossierId,
      required String title,
      Value<String?> linkedDocumentId,
      Value<String?> autoMatchRuleJson,
      Value<int> isMandatory,
      Value<int> sortOrder,
      Value<int> isDeleted,
      required String hlcUpdatedAt,
      required String originDeviceId,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$DossierRequirementsTableUpdateCompanionBuilder =
    DossierRequirementsCompanion Function({
      Value<String> id,
      Value<String> dossierId,
      Value<String> title,
      Value<String?> linkedDocumentId,
      Value<String?> autoMatchRuleJson,
      Value<int> isMandatory,
      Value<int> sortOrder,
      Value<int> isDeleted,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> updatedAt,
      Value<int> rowid,
    });

final class $$DossierRequirementsTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $DossierRequirementsTable,
          DossierRequirement
        > {
  $$DossierRequirementsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $DossiersTable _dossierIdTable(_$AppDatabase db) =>
      db.dossiers.createAlias('dossier_requirements__dossier_id__dossiers__id');

  $$DossiersTableProcessedTableManager get dossierId {
    final $_column = $_itemColumn<String>('dossier_id')!;

    final manager = $$DossiersTableTableManager(
      $_db,
      $_db.dossiers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_dossierIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $DocumentsTable _linkedDocumentIdTable(_$AppDatabase db) => db
      .documents
      .createAlias('dossier_requirements__linked_document_id__documents__id');

  $$DocumentsTableProcessedTableManager? get linkedDocumentId {
    final $_column = $_itemColumn<String>('linked_document_id');
    if ($_column == null) return null;
    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_linkedDocumentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$DossierRequirementsTableFilterComposer
    extends Composer<_$AppDatabase, $DossierRequirementsTable> {
  $$DossierRequirementsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get autoMatchRuleJson => $composableBuilder(
    column: $table.autoMatchRuleJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isMandatory => $composableBuilder(
    column: $table.isMandatory,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$DossiersTableFilterComposer get dossierId {
    final $$DossiersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.dossierId,
      referencedTable: $db.dossiers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DossiersTableFilterComposer(
            $db: $db,
            $table: $db.dossiers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$DocumentsTableFilterComposer get linkedDocumentId {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.linkedDocumentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DossierRequirementsTableOrderingComposer
    extends Composer<_$AppDatabase, $DossierRequirementsTable> {
  $$DossierRequirementsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get autoMatchRuleJson => $composableBuilder(
    column: $table.autoMatchRuleJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isMandatory => $composableBuilder(
    column: $table.isMandatory,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$DossiersTableOrderingComposer get dossierId {
    final $$DossiersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.dossierId,
      referencedTable: $db.dossiers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DossiersTableOrderingComposer(
            $db: $db,
            $table: $db.dossiers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$DocumentsTableOrderingComposer get linkedDocumentId {
    final $$DocumentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.linkedDocumentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableOrderingComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DossierRequirementsTableAnnotationComposer
    extends Composer<_$AppDatabase, $DossierRequirementsTable> {
  $$DossierRequirementsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get autoMatchRuleJson => $composableBuilder(
    column: $table.autoMatchRuleJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isMandatory => $composableBuilder(
    column: $table.isMandatory,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$DossiersTableAnnotationComposer get dossierId {
    final $$DossiersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.dossierId,
      referencedTable: $db.dossiers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DossiersTableAnnotationComposer(
            $db: $db,
            $table: $db.dossiers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$DocumentsTableAnnotationComposer get linkedDocumentId {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.linkedDocumentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DossierRequirementsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DossierRequirementsTable,
          DossierRequirement,
          $$DossierRequirementsTableFilterComposer,
          $$DossierRequirementsTableOrderingComposer,
          $$DossierRequirementsTableAnnotationComposer,
          $$DossierRequirementsTableCreateCompanionBuilder,
          $$DossierRequirementsTableUpdateCompanionBuilder,
          (DossierRequirement, $$DossierRequirementsTableReferences),
          DossierRequirement,
          PrefetchHooks Function({bool dossierId, bool linkedDocumentId})
        > {
  $$DossierRequirementsTableTableManager(
    _$AppDatabase db,
    $DossierRequirementsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DossierRequirementsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DossierRequirementsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$DossierRequirementsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> dossierId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> linkedDocumentId = const Value.absent(),
                Value<String?> autoMatchRuleJson = const Value.absent(),
                Value<int> isMandatory = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DossierRequirementsCompanion(
                id: id,
                dossierId: dossierId,
                title: title,
                linkedDocumentId: linkedDocumentId,
                autoMatchRuleJson: autoMatchRuleJson,
                isMandatory: isMandatory,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String dossierId,
                required String title,
                Value<String?> linkedDocumentId = const Value.absent(),
                Value<String?> autoMatchRuleJson = const Value.absent(),
                Value<int> isMandatory = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => DossierRequirementsCompanion.insert(
                id: id,
                dossierId: dossierId,
                title: title,
                linkedDocumentId: linkedDocumentId,
                autoMatchRuleJson: autoMatchRuleJson,
                isMandatory: isMandatory,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DossierRequirementsTable, DossierRequirement>(
                    table,
                  ),
                  $$DossierRequirementsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({dossierId = false, linkedDocumentId = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (dossierId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.dossierId,
                            referencedTable:
                                $$DossierRequirementsTableReferences
                                    ._dossierIdTable(db),
                            referencedColumn:
                                $$DossierRequirementsTableReferences
                                    ._dossierIdTable(db)
                                    .id,
                          ) as T;
                        }
                        if (linkedDocumentId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.linkedDocumentId,
                            referencedTable:
                                $$DossierRequirementsTableReferences
                                    ._linkedDocumentIdTable(db),
                            referencedColumn:
                                $$DossierRequirementsTableReferences
                                    ._linkedDocumentIdTable(db)
                                    .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [];
                  },
                );
              },
        ),
      );
}

typedef $$DossierRequirementsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DossierRequirementsTable,
      DossierRequirement,
      $$DossierRequirementsTableFilterComposer,
      $$DossierRequirementsTableOrderingComposer,
      $$DossierRequirementsTableAnnotationComposer,
      $$DossierRequirementsTableCreateCompanionBuilder,
      $$DossierRequirementsTableUpdateCompanionBuilder,
      (DossierRequirement, $$DossierRequirementsTableReferences),
      DossierRequirement,
      PrefetchHooks Function({bool dossierId, bool linkedDocumentId})
    >;
typedef $$AuditEntriesTableCreateCompanionBuilder =
    AuditEntriesCompanion Function({
      required String id,
      required String documentId,
      Value<String?> actionItemId,
      required String eventType,
      Value<String> payloadJson,
      required String hlcUpdatedAt,
      required String originDeviceId,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$AuditEntriesTableUpdateCompanionBuilder =
    AuditEntriesCompanion Function({
      Value<String> id,
      Value<String> documentId,
      Value<String?> actionItemId,
      Value<String> eventType,
      Value<String> payloadJson,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> createdAt,
      Value<int> rowid,
    });

final class $$AuditEntriesTableReferences
    extends BaseReferences<_$AppDatabase, $AuditEntriesTable, AuditEntry> {
  $$AuditEntriesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $DocumentsTable _documentIdTable(_$AppDatabase db) =>
      db.documents.createAlias('audit_log__document_id__documents__id');

  $$DocumentsTableProcessedTableManager get documentId {
    final $_column = $_itemColumn<String>('document_id')!;

    final manager = $$DocumentsTableTableManager(
      $_db,
      $_db.documents,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_documentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$AuditEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $AuditEntriesTable> {
  $$AuditEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get actionItemId => $composableBuilder(
    column: $table.actionItemId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get eventType => $composableBuilder(
    column: $table.eventType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$DocumentsTableFilterComposer get documentId {
    final $$DocumentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableFilterComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AuditEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $AuditEntriesTable> {
  $$AuditEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get actionItemId => $composableBuilder(
    column: $table.actionItemId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get eventType => $composableBuilder(
    column: $table.eventType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$DocumentsTableOrderingComposer get documentId {
    final $$DocumentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableOrderingComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AuditEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $AuditEntriesTable> {
  $$AuditEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get actionItemId => $composableBuilder(
    column: $table.actionItemId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get eventType =>
      $composableBuilder(column: $table.eventType, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$DocumentsTableAnnotationComposer get documentId {
    final $$DocumentsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.documentId,
      referencedTable: $db.documents,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DocumentsTableAnnotationComposer(
            $db: $db,
            $table: $db.documents,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AuditEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AuditEntriesTable,
          AuditEntry,
          $$AuditEntriesTableFilterComposer,
          $$AuditEntriesTableOrderingComposer,
          $$AuditEntriesTableAnnotationComposer,
          $$AuditEntriesTableCreateCompanionBuilder,
          $$AuditEntriesTableUpdateCompanionBuilder,
          (AuditEntry, $$AuditEntriesTableReferences),
          AuditEntry,
          PrefetchHooks Function({bool documentId})
        > {
  $$AuditEntriesTableTableManager(_$AppDatabase db, $AuditEntriesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AuditEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AuditEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AuditEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> documentId = const Value.absent(),
                Value<String?> actionItemId = const Value.absent(),
                Value<String> eventType = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AuditEntriesCompanion(
                id: id,
                documentId: documentId,
                actionItemId: actionItemId,
                eventType: eventType,
                payloadJson: payloadJson,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String documentId,
                Value<String?> actionItemId = const Value.absent(),
                required String eventType,
                Value<String> payloadJson = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => AuditEntriesCompanion.insert(
                id: id,
                documentId: documentId,
                actionItemId: actionItemId,
                eventType: eventType,
                payloadJson: payloadJson,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AuditEntriesTable, AuditEntry>(table),
                  $$AuditEntriesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({documentId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (documentId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.documentId,
                        referencedTable: $$AuditEntriesTableReferences
                            ._documentIdTable(db),
                        referencedColumn: $$AuditEntriesTableReferences
                            ._documentIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$AuditEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AuditEntriesTable,
      AuditEntry,
      $$AuditEntriesTableFilterComposer,
      $$AuditEntriesTableOrderingComposer,
      $$AuditEntriesTableAnnotationComposer,
      $$AuditEntriesTableCreateCompanionBuilder,
      $$AuditEntriesTableUpdateCompanionBuilder,
      (AuditEntry, $$AuditEntriesTableReferences),
      AuditEntry,
      PrefetchHooks Function({bool documentId})
    >;
typedef $$SavedPresetsTableCreateCompanionBuilder =
    SavedPresetsCompanion Function({
      required String id,
      required String presetType,
      required String name,
      required String configJson,
      Value<int> isDeleted,
      required String hlcUpdatedAt,
      required String originDeviceId,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$SavedPresetsTableUpdateCompanionBuilder =
    SavedPresetsCompanion Function({
      Value<String> id,
      Value<String> presetType,
      Value<String> name,
      Value<String> configJson,
      Value<int> isDeleted,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$SavedPresetsTableFilterComposer
    extends Composer<_$AppDatabase, $SavedPresetsTable> {
  $$SavedPresetsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get presetType => $composableBuilder(
    column: $table.presetType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get configJson => $composableBuilder(
    column: $table.configJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SavedPresetsTableOrderingComposer
    extends Composer<_$AppDatabase, $SavedPresetsTable> {
  $$SavedPresetsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get presetType => $composableBuilder(
    column: $table.presetType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get configJson => $composableBuilder(
    column: $table.configJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SavedPresetsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SavedPresetsTable> {
  $$SavedPresetsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get presetType => $composableBuilder(
    column: $table.presetType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get configJson => $composableBuilder(
    column: $table.configJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$SavedPresetsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SavedPresetsTable,
          SavedPreset,
          $$SavedPresetsTableFilterComposer,
          $$SavedPresetsTableOrderingComposer,
          $$SavedPresetsTableAnnotationComposer,
          $$SavedPresetsTableCreateCompanionBuilder,
          $$SavedPresetsTableUpdateCompanionBuilder,
          (
            SavedPreset,
            BaseReferences<_$AppDatabase, $SavedPresetsTable, SavedPreset>,
          ),
          SavedPreset,
          PrefetchHooks Function()
        > {
  $$SavedPresetsTableTableManager(_$AppDatabase db, $SavedPresetsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SavedPresetsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SavedPresetsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SavedPresetsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> presetType = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> configJson = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SavedPresetsCompanion(
                id: id,
                presetType: presetType,
                name: name,
                configJson: configJson,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String presetType,
                required String name,
                required String configJson,
                Value<int> isDeleted = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => SavedPresetsCompanion.insert(
                id: id,
                presetType: presetType,
                name: name,
                configJson: configJson,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SavedPresetsTable, SavedPreset>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SavedPresetsTable,
                    SavedPreset
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SavedPresetsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SavedPresetsTable,
      SavedPreset,
      $$SavedPresetsTableFilterComposer,
      $$SavedPresetsTableOrderingComposer,
      $$SavedPresetsTableAnnotationComposer,
      $$SavedPresetsTableCreateCompanionBuilder,
      $$SavedPresetsTableUpdateCompanionBuilder,
      (
        SavedPreset,
        BaseReferences<_$AppDatabase, $SavedPresetsTable, SavedPreset>,
      ),
      SavedPreset,
      PrefetchHooks Function()
    >;
typedef $$PairedDevicesTableCreateCompanionBuilder =
    PairedDevicesCompanion Function({
      required String deviceId,
      required String deviceName,
      required String platform,
      required String certFingerprintSha256,
      Value<String?> lastKnownIp,
      Value<int?> lastKnownPort,
      Value<String?> macAddress,
      Value<String?> lastPulledHlc,
      Value<String?> lastPushedHlc,
      Value<int?> lastSyncAt,
      Value<int> isRevoked,
      Value<String> deviceRole,
      Value<String?> vpnHost,
      Value<int> vpnPort,
      Value<int> fallbackMirrorEnabled,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$PairedDevicesTableUpdateCompanionBuilder =
    PairedDevicesCompanion Function({
      Value<String> deviceId,
      Value<String> deviceName,
      Value<String> platform,
      Value<String> certFingerprintSha256,
      Value<String?> lastKnownIp,
      Value<int?> lastKnownPort,
      Value<String?> macAddress,
      Value<String?> lastPulledHlc,
      Value<String?> lastPushedHlc,
      Value<int?> lastSyncAt,
      Value<int> isRevoked,
      Value<String> deviceRole,
      Value<String?> vpnHost,
      Value<int> vpnPort,
      Value<int> fallbackMirrorEnabled,
      Value<int> createdAt,
      Value<int> rowid,
    });

class $$PairedDevicesTableFilterComposer
    extends Composer<_$AppDatabase, $PairedDevicesTable> {
  $$PairedDevicesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceName => $composableBuilder(
    column: $table.deviceName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get platform => $composableBuilder(
    column: $table.platform,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get certFingerprintSha256 => $composableBuilder(
    column: $table.certFingerprintSha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastKnownIp => $composableBuilder(
    column: $table.lastKnownIp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastKnownPort => $composableBuilder(
    column: $table.lastKnownPort,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get macAddress => $composableBuilder(
    column: $table.macAddress,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastPulledHlc => $composableBuilder(
    column: $table.lastPulledHlc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastPushedHlc => $composableBuilder(
    column: $table.lastPushedHlc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastSyncAt => $composableBuilder(
    column: $table.lastSyncAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isRevoked => $composableBuilder(
    column: $table.isRevoked,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceRole => $composableBuilder(
    column: $table.deviceRole,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get vpnHost => $composableBuilder(
    column: $table.vpnHost,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get vpnPort => $composableBuilder(
    column: $table.vpnPort,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fallbackMirrorEnabled => $composableBuilder(
    column: $table.fallbackMirrorEnabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PairedDevicesTableOrderingComposer
    extends Composer<_$AppDatabase, $PairedDevicesTable> {
  $$PairedDevicesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceName => $composableBuilder(
    column: $table.deviceName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get platform => $composableBuilder(
    column: $table.platform,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get certFingerprintSha256 => $composableBuilder(
    column: $table.certFingerprintSha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastKnownIp => $composableBuilder(
    column: $table.lastKnownIp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastKnownPort => $composableBuilder(
    column: $table.lastKnownPort,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get macAddress => $composableBuilder(
    column: $table.macAddress,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastPulledHlc => $composableBuilder(
    column: $table.lastPulledHlc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastPushedHlc => $composableBuilder(
    column: $table.lastPushedHlc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastSyncAt => $composableBuilder(
    column: $table.lastSyncAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isRevoked => $composableBuilder(
    column: $table.isRevoked,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceRole => $composableBuilder(
    column: $table.deviceRole,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get vpnHost => $composableBuilder(
    column: $table.vpnHost,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get vpnPort => $composableBuilder(
    column: $table.vpnPort,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fallbackMirrorEnabled => $composableBuilder(
    column: $table.fallbackMirrorEnabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PairedDevicesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PairedDevicesTable> {
  $$PairedDevicesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get deviceName => $composableBuilder(
    column: $table.deviceName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get platform =>
      $composableBuilder(column: $table.platform, builder: (column) => column);

  GeneratedColumn<String> get certFingerprintSha256 => $composableBuilder(
    column: $table.certFingerprintSha256,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastKnownIp => $composableBuilder(
    column: $table.lastKnownIp,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastKnownPort => $composableBuilder(
    column: $table.lastKnownPort,
    builder: (column) => column,
  );

  GeneratedColumn<String> get macAddress => $composableBuilder(
    column: $table.macAddress,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastPulledHlc => $composableBuilder(
    column: $table.lastPulledHlc,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastPushedHlc => $composableBuilder(
    column: $table.lastPushedHlc,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastSyncAt => $composableBuilder(
    column: $table.lastSyncAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isRevoked =>
      $composableBuilder(column: $table.isRevoked, builder: (column) => column);

  GeneratedColumn<String> get deviceRole => $composableBuilder(
    column: $table.deviceRole,
    builder: (column) => column,
  );

  GeneratedColumn<String> get vpnHost =>
      $composableBuilder(column: $table.vpnHost, builder: (column) => column);

  GeneratedColumn<int> get vpnPort =>
      $composableBuilder(column: $table.vpnPort, builder: (column) => column);

  GeneratedColumn<int> get fallbackMirrorEnabled => $composableBuilder(
    column: $table.fallbackMirrorEnabled,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$PairedDevicesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PairedDevicesTable,
          PairedDevice,
          $$PairedDevicesTableFilterComposer,
          $$PairedDevicesTableOrderingComposer,
          $$PairedDevicesTableAnnotationComposer,
          $$PairedDevicesTableCreateCompanionBuilder,
          $$PairedDevicesTableUpdateCompanionBuilder,
          (
            PairedDevice,
            BaseReferences<_$AppDatabase, $PairedDevicesTable, PairedDevice>,
          ),
          PairedDevice,
          PrefetchHooks Function()
        > {
  $$PairedDevicesTableTableManager(_$AppDatabase db, $PairedDevicesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PairedDevicesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PairedDevicesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PairedDevicesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> deviceId = const Value.absent(),
                Value<String> deviceName = const Value.absent(),
                Value<String> platform = const Value.absent(),
                Value<String> certFingerprintSha256 = const Value.absent(),
                Value<String?> lastKnownIp = const Value.absent(),
                Value<int?> lastKnownPort = const Value.absent(),
                Value<String?> macAddress = const Value.absent(),
                Value<String?> lastPulledHlc = const Value.absent(),
                Value<String?> lastPushedHlc = const Value.absent(),
                Value<int?> lastSyncAt = const Value.absent(),
                Value<int> isRevoked = const Value.absent(),
                Value<String> deviceRole = const Value.absent(),
                Value<String?> vpnHost = const Value.absent(),
                Value<int> vpnPort = const Value.absent(),
                Value<int> fallbackMirrorEnabled = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PairedDevicesCompanion(
                deviceId: deviceId,
                deviceName: deviceName,
                platform: platform,
                certFingerprintSha256: certFingerprintSha256,
                lastKnownIp: lastKnownIp,
                lastKnownPort: lastKnownPort,
                macAddress: macAddress,
                lastPulledHlc: lastPulledHlc,
                lastPushedHlc: lastPushedHlc,
                lastSyncAt: lastSyncAt,
                isRevoked: isRevoked,
                deviceRole: deviceRole,
                vpnHost: vpnHost,
                vpnPort: vpnPort,
                fallbackMirrorEnabled: fallbackMirrorEnabled,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String deviceId,
                required String deviceName,
                required String platform,
                required String certFingerprintSha256,
                Value<String?> lastKnownIp = const Value.absent(),
                Value<int?> lastKnownPort = const Value.absent(),
                Value<String?> macAddress = const Value.absent(),
                Value<String?> lastPulledHlc = const Value.absent(),
                Value<String?> lastPushedHlc = const Value.absent(),
                Value<int?> lastSyncAt = const Value.absent(),
                Value<int> isRevoked = const Value.absent(),
                Value<String> deviceRole = const Value.absent(),
                Value<String?> vpnHost = const Value.absent(),
                Value<int> vpnPort = const Value.absent(),
                Value<int> fallbackMirrorEnabled = const Value.absent(),
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => PairedDevicesCompanion.insert(
                deviceId: deviceId,
                deviceName: deviceName,
                platform: platform,
                certFingerprintSha256: certFingerprintSha256,
                lastKnownIp: lastKnownIp,
                lastKnownPort: lastKnownPort,
                macAddress: macAddress,
                lastPulledHlc: lastPulledHlc,
                lastPushedHlc: lastPushedHlc,
                lastSyncAt: lastSyncAt,
                isRevoked: isRevoked,
                deviceRole: deviceRole,
                vpnHost: vpnHost,
                vpnPort: vpnPort,
                fallbackMirrorEnabled: fallbackMirrorEnabled,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PairedDevicesTable, PairedDevice>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PairedDevicesTable,
                    PairedDevice
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PairedDevicesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PairedDevicesTable,
      PairedDevice,
      $$PairedDevicesTableFilterComposer,
      $$PairedDevicesTableOrderingComposer,
      $$PairedDevicesTableAnnotationComposer,
      $$PairedDevicesTableCreateCompanionBuilder,
      $$PairedDevicesTableUpdateCompanionBuilder,
      (
        PairedDevice,
        BaseReferences<_$AppDatabase, $PairedDevicesTable, PairedDevice>,
      ),
      PairedDevice,
      PrefetchHooks Function()
    >;
typedef $$SyncChangelogsTableCreateCompanionBuilder =
    SyncChangelogsCompanion Function({
      Value<int> seqId,
      required String hlcTs,
      required String entityType,
      required String entityId,
      required String operation,
      required String payloadJson,
      required String originDeviceId,
    });
typedef $$SyncChangelogsTableUpdateCompanionBuilder =
    SyncChangelogsCompanion Function({
      Value<int> seqId,
      Value<String> hlcTs,
      Value<String> entityType,
      Value<String> entityId,
      Value<String> operation,
      Value<String> payloadJson,
      Value<String> originDeviceId,
    });

class $$SyncChangelogsTableFilterComposer
    extends Composer<_$AppDatabase, $SyncChangelogsTable> {
  $$SyncChangelogsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get seqId => $composableBuilder(
    column: $table.seqId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcTs => $composableBuilder(
    column: $table.hlcTs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get operation => $composableBuilder(
    column: $table.operation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncChangelogsTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncChangelogsTable> {
  $$SyncChangelogsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get seqId => $composableBuilder(
    column: $table.seqId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcTs => $composableBuilder(
    column: $table.hlcTs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get operation => $composableBuilder(
    column: $table.operation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncChangelogsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncChangelogsTable> {
  $$SyncChangelogsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get seqId =>
      $composableBuilder(column: $table.seqId, builder: (column) => column);

  GeneratedColumn<String> get hlcTs =>
      $composableBuilder(column: $table.hlcTs, builder: (column) => column);

  GeneratedColumn<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get operation =>
      $composableBuilder(column: $table.operation, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );
}

class $$SyncChangelogsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncChangelogsTable,
          SyncChange,
          $$SyncChangelogsTableFilterComposer,
          $$SyncChangelogsTableOrderingComposer,
          $$SyncChangelogsTableAnnotationComposer,
          $$SyncChangelogsTableCreateCompanionBuilder,
          $$SyncChangelogsTableUpdateCompanionBuilder,
          (
            SyncChange,
            BaseReferences<_$AppDatabase, $SyncChangelogsTable, SyncChange>,
          ),
          SyncChange,
          PrefetchHooks Function()
        > {
  $$SyncChangelogsTableTableManager(
    _$AppDatabase db,
    $SyncChangelogsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncChangelogsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncChangelogsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncChangelogsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> seqId = const Value.absent(),
                Value<String> hlcTs = const Value.absent(),
                Value<String> entityType = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<String> operation = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
              }) => SyncChangelogsCompanion(
                seqId: seqId,
                hlcTs: hlcTs,
                entityType: entityType,
                entityId: entityId,
                operation: operation,
                payloadJson: payloadJson,
                originDeviceId: originDeviceId,
              ),
          createCompanionCallback:
              ({
                Value<int> seqId = const Value.absent(),
                required String hlcTs,
                required String entityType,
                required String entityId,
                required String operation,
                required String payloadJson,
                required String originDeviceId,
              }) => SyncChangelogsCompanion.insert(
                seqId: seqId,
                hlcTs: hlcTs,
                entityType: entityType,
                entityId: entityId,
                operation: operation,
                payloadJson: payloadJson,
                originDeviceId: originDeviceId,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncChangelogsTable, SyncChange>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SyncChangelogsTable,
                    SyncChange
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncChangelogsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncChangelogsTable,
      SyncChange,
      $$SyncChangelogsTableFilterComposer,
      $$SyncChangelogsTableOrderingComposer,
      $$SyncChangelogsTableAnnotationComposer,
      $$SyncChangelogsTableCreateCompanionBuilder,
      $$SyncChangelogsTableUpdateCompanionBuilder,
      (
        SyncChange,
        BaseReferences<_$AppDatabase, $SyncChangelogsTable, SyncChange>,
      ),
      SyncChange,
      PrefetchHooks Function()
    >;
typedef $$SyncBlobQueuesTableCreateCompanionBuilder =
    SyncBlobQueuesCompanion Function({
      required String blobUuid,
      required String direction,
      Value<String?> targetDeviceId,
      required int totalBytes,
      Value<int> transferredBytes,
      Value<int> priority,
      Value<int> retryCount,
      Value<String> status,
      Value<String?> lastError,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$SyncBlobQueuesTableUpdateCompanionBuilder =
    SyncBlobQueuesCompanion Function({
      Value<String> blobUuid,
      Value<String> direction,
      Value<String?> targetDeviceId,
      Value<int> totalBytes,
      Value<int> transferredBytes,
      Value<int> priority,
      Value<int> retryCount,
      Value<String> status,
      Value<String?> lastError,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$SyncBlobQueuesTableFilterComposer
    extends Composer<_$AppDatabase, $SyncBlobQueuesTable> {
  $$SyncBlobQueuesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get blobUuid => $composableBuilder(
    column: $table.blobUuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetDeviceId => $composableBuilder(
    column: $table.targetDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalBytes => $composableBuilder(
    column: $table.totalBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get transferredBytes => $composableBuilder(
    column: $table.transferredBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncBlobQueuesTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncBlobQueuesTable> {
  $$SyncBlobQueuesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get blobUuid => $composableBuilder(
    column: $table.blobUuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetDeviceId => $composableBuilder(
    column: $table.targetDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalBytes => $composableBuilder(
    column: $table.totalBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get transferredBytes => $composableBuilder(
    column: $table.transferredBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncBlobQueuesTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncBlobQueuesTable> {
  $$SyncBlobQueuesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get blobUuid =>
      $composableBuilder(column: $table.blobUuid, builder: (column) => column);

  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<String> get targetDeviceId => $composableBuilder(
    column: $table.targetDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get totalBytes => $composableBuilder(
    column: $table.totalBytes,
    builder: (column) => column,
  );

  GeneratedColumn<int> get transferredBytes => $composableBuilder(
    column: $table.transferredBytes,
    builder: (column) => column,
  );

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<int> get retryCount => $composableBuilder(
    column: $table.retryCount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$SyncBlobQueuesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncBlobQueuesTable,
          SyncBlobTask,
          $$SyncBlobQueuesTableFilterComposer,
          $$SyncBlobQueuesTableOrderingComposer,
          $$SyncBlobQueuesTableAnnotationComposer,
          $$SyncBlobQueuesTableCreateCompanionBuilder,
          $$SyncBlobQueuesTableUpdateCompanionBuilder,
          (
            SyncBlobTask,
            BaseReferences<_$AppDatabase, $SyncBlobQueuesTable, SyncBlobTask>,
          ),
          SyncBlobTask,
          PrefetchHooks Function()
        > {
  $$SyncBlobQueuesTableTableManager(
    _$AppDatabase db,
    $SyncBlobQueuesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncBlobQueuesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncBlobQueuesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncBlobQueuesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> blobUuid = const Value.absent(),
                Value<String> direction = const Value.absent(),
                Value<String?> targetDeviceId = const Value.absent(),
                Value<int> totalBytes = const Value.absent(),
                Value<int> transferredBytes = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<int> retryCount = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncBlobQueuesCompanion(
                blobUuid: blobUuid,
                direction: direction,
                targetDeviceId: targetDeviceId,
                totalBytes: totalBytes,
                transferredBytes: transferredBytes,
                priority: priority,
                retryCount: retryCount,
                status: status,
                lastError: lastError,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String blobUuid,
                required String direction,
                Value<String?> targetDeviceId = const Value.absent(),
                required int totalBytes,
                Value<int> transferredBytes = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<int> retryCount = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => SyncBlobQueuesCompanion.insert(
                blobUuid: blobUuid,
                direction: direction,
                targetDeviceId: targetDeviceId,
                totalBytes: totalBytes,
                transferredBytes: transferredBytes,
                priority: priority,
                retryCount: retryCount,
                status: status,
                lastError: lastError,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncBlobQueuesTable, SyncBlobTask>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SyncBlobQueuesTable,
                    SyncBlobTask
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncBlobQueuesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncBlobQueuesTable,
      SyncBlobTask,
      $$SyncBlobQueuesTableFilterComposer,
      $$SyncBlobQueuesTableOrderingComposer,
      $$SyncBlobQueuesTableAnnotationComposer,
      $$SyncBlobQueuesTableCreateCompanionBuilder,
      $$SyncBlobQueuesTableUpdateCompanionBuilder,
      (
        SyncBlobTask,
        BaseReferences<_$AppDatabase, $SyncBlobQueuesTable, SyncBlobTask>,
      ),
      SyncBlobTask,
      PrefetchHooks Function()
    >;
typedef $$SyncConflictsTableCreateCompanionBuilder =
    SyncConflictsCompanion Function({
      required String id,
      required String entityType,
      required String entityId,
      required String fieldName,
      Value<String?> localValueJson,
      Value<String?> remoteValueJson,
      Value<String?> remoteDeviceName,
      Value<int> resolved,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$SyncConflictsTableUpdateCompanionBuilder =
    SyncConflictsCompanion Function({
      Value<String> id,
      Value<String> entityType,
      Value<String> entityId,
      Value<String> fieldName,
      Value<String?> localValueJson,
      Value<String?> remoteValueJson,
      Value<String?> remoteDeviceName,
      Value<int> resolved,
      Value<int> createdAt,
      Value<int> rowid,
    });

class $$SyncConflictsTableFilterComposer
    extends Composer<_$AppDatabase, $SyncConflictsTable> {
  $$SyncConflictsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fieldName => $composableBuilder(
    column: $table.fieldName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localValueJson => $composableBuilder(
    column: $table.localValueJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get remoteValueJson => $composableBuilder(
    column: $table.remoteValueJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get remoteDeviceName => $composableBuilder(
    column: $table.remoteDeviceName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get resolved => $composableBuilder(
    column: $table.resolved,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncConflictsTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncConflictsTable> {
  $$SyncConflictsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fieldName => $composableBuilder(
    column: $table.fieldName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localValueJson => $composableBuilder(
    column: $table.localValueJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get remoteValueJson => $composableBuilder(
    column: $table.remoteValueJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get remoteDeviceName => $composableBuilder(
    column: $table.remoteDeviceName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get resolved => $composableBuilder(
    column: $table.resolved,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncConflictsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncConflictsTable> {
  $$SyncConflictsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get fieldName =>
      $composableBuilder(column: $table.fieldName, builder: (column) => column);

  GeneratedColumn<String> get localValueJson => $composableBuilder(
    column: $table.localValueJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get remoteValueJson => $composableBuilder(
    column: $table.remoteValueJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get remoteDeviceName => $composableBuilder(
    column: $table.remoteDeviceName,
    builder: (column) => column,
  );

  GeneratedColumn<int> get resolved =>
      $composableBuilder(column: $table.resolved, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$SyncConflictsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncConflictsTable,
          SyncConflict,
          $$SyncConflictsTableFilterComposer,
          $$SyncConflictsTableOrderingComposer,
          $$SyncConflictsTableAnnotationComposer,
          $$SyncConflictsTableCreateCompanionBuilder,
          $$SyncConflictsTableUpdateCompanionBuilder,
          (
            SyncConflict,
            BaseReferences<_$AppDatabase, $SyncConflictsTable, SyncConflict>,
          ),
          SyncConflict,
          PrefetchHooks Function()
        > {
  $$SyncConflictsTableTableManager(_$AppDatabase db, $SyncConflictsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncConflictsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncConflictsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncConflictsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> entityType = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<String> fieldName = const Value.absent(),
                Value<String?> localValueJson = const Value.absent(),
                Value<String?> remoteValueJson = const Value.absent(),
                Value<String?> remoteDeviceName = const Value.absent(),
                Value<int> resolved = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncConflictsCompanion(
                id: id,
                entityType: entityType,
                entityId: entityId,
                fieldName: fieldName,
                localValueJson: localValueJson,
                remoteValueJson: remoteValueJson,
                remoteDeviceName: remoteDeviceName,
                resolved: resolved,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String entityType,
                required String entityId,
                required String fieldName,
                Value<String?> localValueJson = const Value.absent(),
                Value<String?> remoteValueJson = const Value.absent(),
                Value<String?> remoteDeviceName = const Value.absent(),
                Value<int> resolved = const Value.absent(),
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => SyncConflictsCompanion.insert(
                id: id,
                entityType: entityType,
                entityId: entityId,
                fieldName: fieldName,
                localValueJson: localValueJson,
                remoteValueJson: remoteValueJson,
                remoteDeviceName: remoteDeviceName,
                resolved: resolved,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncConflictsTable, SyncConflict>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SyncConflictsTable,
                    SyncConflict
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncConflictsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncConflictsTable,
      SyncConflict,
      $$SyncConflictsTableFilterComposer,
      $$SyncConflictsTableOrderingComposer,
      $$SyncConflictsTableAnnotationComposer,
      $$SyncConflictsTableCreateCompanionBuilder,
      $$SyncConflictsTableUpdateCompanionBuilder,
      (
        SyncConflict,
        BaseReferences<_$AppDatabase, $SyncConflictsTable, SyncConflict>,
      ),
      SyncConflict,
      PrefetchHooks Function()
    >;
typedef $$SmartFoldersTableCreateCompanionBuilder =
    SmartFoldersCompanion Function({
      required String id,
      required String workspaceId,
      required String name,
      Value<String?> icon,
      Value<String?> colorHex,
      required String filterQueryJson,
      Value<int> sortOrder,
      Value<int> isDeleted,
      required String hlcUpdatedAt,
      required String originDeviceId,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$SmartFoldersTableUpdateCompanionBuilder =
    SmartFoldersCompanion Function({
      Value<String> id,
      Value<String> workspaceId,
      Value<String> name,
      Value<String?> icon,
      Value<String?> colorHex,
      Value<String> filterQueryJson,
      Value<int> sortOrder,
      Value<int> isDeleted,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> updatedAt,
      Value<int> rowid,
    });

final class $$SmartFoldersTableReferences
    extends BaseReferences<_$AppDatabase, $SmartFoldersTable, SmartFolder> {
  $$SmartFoldersTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $WorkspacesTable _workspaceIdTable(_$AppDatabase db) =>
      db.workspaces.createAlias('smart_folders__workspace_id__workspaces__id');

  $$WorkspacesTableProcessedTableManager get workspaceId {
    final $_column = $_itemColumn<String>('workspace_id')!;

    final manager = $$WorkspacesTableTableManager(
      $_db,
      $_db.workspaces,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_workspaceIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$SmartFoldersTableFilterComposer
    extends Composer<_$AppDatabase, $SmartFoldersTable> {
  $$SmartFoldersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get icon => $composableBuilder(
    column: $table.icon,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get colorHex => $composableBuilder(
    column: $table.colorHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get filterQueryJson => $composableBuilder(
    column: $table.filterQueryJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$WorkspacesTableFilterComposer get workspaceId {
    final $$WorkspacesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableFilterComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SmartFoldersTableOrderingComposer
    extends Composer<_$AppDatabase, $SmartFoldersTable> {
  $$SmartFoldersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get icon => $composableBuilder(
    column: $table.icon,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get colorHex => $composableBuilder(
    column: $table.colorHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get filterQueryJson => $composableBuilder(
    column: $table.filterQueryJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$WorkspacesTableOrderingComposer get workspaceId {
    final $$WorkspacesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableOrderingComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SmartFoldersTableAnnotationComposer
    extends Composer<_$AppDatabase, $SmartFoldersTable> {
  $$SmartFoldersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get icon =>
      $composableBuilder(column: $table.icon, builder: (column) => column);

  GeneratedColumn<String> get colorHex =>
      $composableBuilder(column: $table.colorHex, builder: (column) => column);

  GeneratedColumn<String> get filterQueryJson => $composableBuilder(
    column: $table.filterQueryJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$WorkspacesTableAnnotationComposer get workspaceId {
    final $$WorkspacesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableAnnotationComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SmartFoldersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SmartFoldersTable,
          SmartFolder,
          $$SmartFoldersTableFilterComposer,
          $$SmartFoldersTableOrderingComposer,
          $$SmartFoldersTableAnnotationComposer,
          $$SmartFoldersTableCreateCompanionBuilder,
          $$SmartFoldersTableUpdateCompanionBuilder,
          (SmartFolder, $$SmartFoldersTableReferences),
          SmartFolder,
          PrefetchHooks Function({bool workspaceId})
        > {
  $$SmartFoldersTableTableManager(_$AppDatabase db, $SmartFoldersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SmartFoldersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SmartFoldersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SmartFoldersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> workspaceId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> icon = const Value.absent(),
                Value<String?> colorHex = const Value.absent(),
                Value<String> filterQueryJson = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SmartFoldersCompanion(
                id: id,
                workspaceId: workspaceId,
                name: name,
                icon: icon,
                colorHex: colorHex,
                filterQueryJson: filterQueryJson,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String workspaceId,
                required String name,
                Value<String?> icon = const Value.absent(),
                Value<String?> colorHex = const Value.absent(),
                required String filterQueryJson,
                Value<int> sortOrder = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => SmartFoldersCompanion.insert(
                id: id,
                workspaceId: workspaceId,
                name: name,
                icon: icon,
                colorHex: colorHex,
                filterQueryJson: filterQueryJson,
                sortOrder: sortOrder,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SmartFoldersTable, SmartFolder>(table),
                  $$SmartFoldersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({workspaceId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (workspaceId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.workspaceId,
                        referencedTable: $$SmartFoldersTableReferences
                            ._workspaceIdTable(db),
                        referencedColumn: $$SmartFoldersTableReferences
                            ._workspaceIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$SmartFoldersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SmartFoldersTable,
      SmartFolder,
      $$SmartFoldersTableFilterComposer,
      $$SmartFoldersTableOrderingComposer,
      $$SmartFoldersTableAnnotationComposer,
      $$SmartFoldersTableCreateCompanionBuilder,
      $$SmartFoldersTableUpdateCompanionBuilder,
      (SmartFolder, $$SmartFoldersTableReferences),
      SmartFolder,
      PrefetchHooks Function({bool workspaceId})
    >;
typedef $$RoutingRulesTableCreateCompanionBuilder =
    RoutingRulesCompanion Function({
      required String id,
      required String workspaceId,
      required String name,
      Value<int> priority,
      Value<int> isEnabled,
      required String conditionsJson,
      Value<String?> targetFolderId,
      Value<String?> targetPathTemplate,
      Value<String?> actionsJson,
      Value<double> minConfidence,
      Value<int> isDeleted,
      required String hlcUpdatedAt,
      required String originDeviceId,
      Value<int> rowid,
    });
typedef $$RoutingRulesTableUpdateCompanionBuilder =
    RoutingRulesCompanion Function({
      Value<String> id,
      Value<String> workspaceId,
      Value<String> name,
      Value<int> priority,
      Value<int> isEnabled,
      Value<String> conditionsJson,
      Value<String?> targetFolderId,
      Value<String?> targetPathTemplate,
      Value<String?> actionsJson,
      Value<double> minConfidence,
      Value<int> isDeleted,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> rowid,
    });

final class $$RoutingRulesTableReferences
    extends BaseReferences<_$AppDatabase, $RoutingRulesTable, RoutingRule> {
  $$RoutingRulesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $WorkspacesTable _workspaceIdTable(_$AppDatabase db) =>
      db.workspaces.createAlias('routing_rules__workspace_id__workspaces__id');

  $$WorkspacesTableProcessedTableManager get workspaceId {
    final $_column = $_itemColumn<String>('workspace_id')!;

    final manager = $$WorkspacesTableTableManager(
      $_db,
      $_db.workspaces,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_workspaceIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ArchiveFoldersTable _targetFolderIdTable(_$AppDatabase db) => db
      .archiveFolders
      .createAlias('routing_rules__target_folder_id__archive_folders__id');

  $$ArchiveFoldersTableProcessedTableManager? get targetFolderId {
    final $_column = $_itemColumn<String>('target_folder_id');
    if ($_column == null) return null;
    final manager = $$ArchiveFoldersTableTableManager(
      $_db,
      $_db.archiveFolders,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_targetFolderIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$RoutingRulesTableFilterComposer
    extends Composer<_$AppDatabase, $RoutingRulesTable> {
  $$RoutingRulesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isEnabled => $composableBuilder(
    column: $table.isEnabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conditionsJson => $composableBuilder(
    column: $table.conditionsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetPathTemplate => $composableBuilder(
    column: $table.targetPathTemplate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get actionsJson => $composableBuilder(
    column: $table.actionsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get minConfidence => $composableBuilder(
    column: $table.minConfidence,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  $$WorkspacesTableFilterComposer get workspaceId {
    final $$WorkspacesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableFilterComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ArchiveFoldersTableFilterComposer get targetFolderId {
    final $$ArchiveFoldersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetFolderId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableFilterComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$RoutingRulesTableOrderingComposer
    extends Composer<_$AppDatabase, $RoutingRulesTable> {
  $$RoutingRulesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isEnabled => $composableBuilder(
    column: $table.isEnabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conditionsJson => $composableBuilder(
    column: $table.conditionsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetPathTemplate => $composableBuilder(
    column: $table.targetPathTemplate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get actionsJson => $composableBuilder(
    column: $table.actionsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get minConfidence => $composableBuilder(
    column: $table.minConfidence,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  $$WorkspacesTableOrderingComposer get workspaceId {
    final $$WorkspacesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableOrderingComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ArchiveFoldersTableOrderingComposer get targetFolderId {
    final $$ArchiveFoldersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetFolderId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableOrderingComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$RoutingRulesTableAnnotationComposer
    extends Composer<_$AppDatabase, $RoutingRulesTable> {
  $$RoutingRulesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<int> get isEnabled =>
      $composableBuilder(column: $table.isEnabled, builder: (column) => column);

  GeneratedColumn<String> get conditionsJson => $composableBuilder(
    column: $table.conditionsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetPathTemplate => $composableBuilder(
    column: $table.targetPathTemplate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get actionsJson => $composableBuilder(
    column: $table.actionsJson,
    builder: (column) => column,
  );

  GeneratedColumn<double> get minConfidence => $composableBuilder(
    column: $table.minConfidence,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  $$WorkspacesTableAnnotationComposer get workspaceId {
    final $$WorkspacesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.workspaceId,
      referencedTable: $db.workspaces,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WorkspacesTableAnnotationComposer(
            $db: $db,
            $table: $db.workspaces,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ArchiveFoldersTableAnnotationComposer get targetFolderId {
    final $$ArchiveFoldersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetFolderId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableAnnotationComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$RoutingRulesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RoutingRulesTable,
          RoutingRule,
          $$RoutingRulesTableFilterComposer,
          $$RoutingRulesTableOrderingComposer,
          $$RoutingRulesTableAnnotationComposer,
          $$RoutingRulesTableCreateCompanionBuilder,
          $$RoutingRulesTableUpdateCompanionBuilder,
          (RoutingRule, $$RoutingRulesTableReferences),
          RoutingRule,
          PrefetchHooks Function({bool workspaceId, bool targetFolderId})
        > {
  $$RoutingRulesTableTableManager(_$AppDatabase db, $RoutingRulesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RoutingRulesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RoutingRulesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RoutingRulesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> workspaceId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<int> isEnabled = const Value.absent(),
                Value<String> conditionsJson = const Value.absent(),
                Value<String?> targetFolderId = const Value.absent(),
                Value<String?> targetPathTemplate = const Value.absent(),
                Value<String?> actionsJson = const Value.absent(),
                Value<double> minConfidence = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RoutingRulesCompanion(
                id: id,
                workspaceId: workspaceId,
                name: name,
                priority: priority,
                isEnabled: isEnabled,
                conditionsJson: conditionsJson,
                targetFolderId: targetFolderId,
                targetPathTemplate: targetPathTemplate,
                actionsJson: actionsJson,
                minConfidence: minConfidence,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String workspaceId,
                required String name,
                Value<int> priority = const Value.absent(),
                Value<int> isEnabled = const Value.absent(),
                required String conditionsJson,
                Value<String?> targetFolderId = const Value.absent(),
                Value<String?> targetPathTemplate = const Value.absent(),
                Value<String?> actionsJson = const Value.absent(),
                Value<double> minConfidence = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                required String hlcUpdatedAt,
                required String originDeviceId,
                Value<int> rowid = const Value.absent(),
              }) => RoutingRulesCompanion.insert(
                id: id,
                workspaceId: workspaceId,
                name: name,
                priority: priority,
                isEnabled: isEnabled,
                conditionsJson: conditionsJson,
                targetFolderId: targetFolderId,
                targetPathTemplate: targetPathTemplate,
                actionsJson: actionsJson,
                minConfidence: minConfidence,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RoutingRulesTable, RoutingRule>(table),
                  $$RoutingRulesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({workspaceId = false, targetFolderId = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (workspaceId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.workspaceId,
                            referencedTable: $$RoutingRulesTableReferences
                                ._workspaceIdTable(db),
                            referencedColumn: $$RoutingRulesTableReferences
                                ._workspaceIdTable(db)
                                .id,
                          ) as T;
                        }
                        if (targetFolderId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.targetFolderId,
                            referencedTable: $$RoutingRulesTableReferences
                                ._targetFolderIdTable(db),
                            referencedColumn: $$RoutingRulesTableReferences
                                ._targetFolderIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [];
                  },
                );
              },
        ),
      );
}

typedef $$RoutingRulesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RoutingRulesTable,
      RoutingRule,
      $$RoutingRulesTableFilterComposer,
      $$RoutingRulesTableOrderingComposer,
      $$RoutingRulesTableAnnotationComposer,
      $$RoutingRulesTableCreateCompanionBuilder,
      $$RoutingRulesTableUpdateCompanionBuilder,
      (RoutingRule, $$RoutingRulesTableReferences),
      RoutingRule,
      PrefetchHooks Function({bool workspaceId, bool targetFolderId})
    >;
typedef $$FolderClassifierTermsTableCreateCompanionBuilder =
    FolderClassifierTermsCompanion Function({
      required String folderId,
      required String term,
      Value<double> manualWeight,
      Value<int> learnedCount,
      required int updatedAt,
      Value<int> isDeleted,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> rowid,
    });
typedef $$FolderClassifierTermsTableUpdateCompanionBuilder =
    FolderClassifierTermsCompanion Function({
      Value<String> folderId,
      Value<String> term,
      Value<double> manualWeight,
      Value<int> learnedCount,
      Value<int> updatedAt,
      Value<int> isDeleted,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> rowid,
    });

final class $$FolderClassifierTermsTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $FolderClassifierTermsTable,
          FolderClassifierTerm
        > {
  $$FolderClassifierTermsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ArchiveFoldersTable _folderIdTable(_$AppDatabase db) => db
      .archiveFolders
      .createAlias('folder_classifier_terms__folder_id__archive_folders__id');

  $$ArchiveFoldersTableProcessedTableManager get folderId {
    final $_column = $_itemColumn<String>('folder_id')!;

    final manager = $$ArchiveFoldersTableTableManager(
      $_db,
      $_db.archiveFolders,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_folderIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$FolderClassifierTermsTableFilterComposer
    extends Composer<_$AppDatabase, $FolderClassifierTermsTable> {
  $$FolderClassifierTermsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get term => $composableBuilder(
    column: $table.term,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get manualWeight => $composableBuilder(
    column: $table.manualWeight,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get learnedCount => $composableBuilder(
    column: $table.learnedCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  $$ArchiveFoldersTableFilterComposer get folderId {
    final $$ArchiveFoldersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableFilterComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$FolderClassifierTermsTableOrderingComposer
    extends Composer<_$AppDatabase, $FolderClassifierTermsTable> {
  $$FolderClassifierTermsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get term => $composableBuilder(
    column: $table.term,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get manualWeight => $composableBuilder(
    column: $table.manualWeight,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get learnedCount => $composableBuilder(
    column: $table.learnedCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  $$ArchiveFoldersTableOrderingComposer get folderId {
    final $$ArchiveFoldersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableOrderingComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$FolderClassifierTermsTableAnnotationComposer
    extends Composer<_$AppDatabase, $FolderClassifierTermsTable> {
  $$FolderClassifierTermsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get term =>
      $composableBuilder(column: $table.term, builder: (column) => column);

  GeneratedColumn<double> get manualWeight => $composableBuilder(
    column: $table.manualWeight,
    builder: (column) => column,
  );

  GeneratedColumn<int> get learnedCount => $composableBuilder(
    column: $table.learnedCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );

  $$ArchiveFoldersTableAnnotationComposer get folderId {
    final $$ArchiveFoldersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.folderId,
      referencedTable: $db.archiveFolders,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ArchiveFoldersTableAnnotationComposer(
            $db: $db,
            $table: $db.archiveFolders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$FolderClassifierTermsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FolderClassifierTermsTable,
          FolderClassifierTerm,
          $$FolderClassifierTermsTableFilterComposer,
          $$FolderClassifierTermsTableOrderingComposer,
          $$FolderClassifierTermsTableAnnotationComposer,
          $$FolderClassifierTermsTableCreateCompanionBuilder,
          $$FolderClassifierTermsTableUpdateCompanionBuilder,
          (FolderClassifierTerm, $$FolderClassifierTermsTableReferences),
          FolderClassifierTerm,
          PrefetchHooks Function({bool folderId})
        > {
  $$FolderClassifierTermsTableTableManager(
    _$AppDatabase db,
    $FolderClassifierTermsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FolderClassifierTermsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$FolderClassifierTermsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$FolderClassifierTermsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> folderId = const Value.absent(),
                Value<String> term = const Value.absent(),
                Value<double> manualWeight = const Value.absent(),
                Value<int> learnedCount = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FolderClassifierTermsCompanion(
                folderId: folderId,
                term: term,
                manualWeight: manualWeight,
                learnedCount: learnedCount,
                updatedAt: updatedAt,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String folderId,
                required String term,
                Value<double> manualWeight = const Value.absent(),
                Value<int> learnedCount = const Value.absent(),
                required int updatedAt,
                Value<int> isDeleted = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FolderClassifierTermsCompanion.insert(
                folderId: folderId,
                term: term,
                manualWeight: manualWeight,
                learnedCount: learnedCount,
                updatedAt: updatedAt,
                isDeleted: isDeleted,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $FolderClassifierTermsTable,
                    FolderClassifierTerm
                  >(table),
                  $$FolderClassifierTermsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({folderId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (folderId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.folderId,
                        referencedTable: $$FolderClassifierTermsTableReferences
                            ._folderIdTable(db),
                        referencedColumn: $$FolderClassifierTermsTableReferences
                            ._folderIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$FolderClassifierTermsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FolderClassifierTermsTable,
      FolderClassifierTerm,
      $$FolderClassifierTermsTableFilterComposer,
      $$FolderClassifierTermsTableOrderingComposer,
      $$FolderClassifierTermsTableAnnotationComposer,
      $$FolderClassifierTermsTableCreateCompanionBuilder,
      $$FolderClassifierTermsTableUpdateCompanionBuilder,
      (FolderClassifierTerm, $$FolderClassifierTermsTableReferences),
      FolderClassifierTerm,
      PrefetchHooks Function({bool folderId})
    >;
typedef $$RoutingBatchesTableCreateCompanionBuilder =
    RoutingBatchesCompanion Function({
      required String id,
      required String description,
      required String movesJson,
      Value<int> isReverted,
      Value<int> isDeleted,
      required int createdAt,
      required String hlcUpdatedAt,
      required String originDeviceId,
      Value<int> rowid,
    });
typedef $$RoutingBatchesTableUpdateCompanionBuilder =
    RoutingBatchesCompanion Function({
      Value<String> id,
      Value<String> description,
      Value<String> movesJson,
      Value<int> isReverted,
      Value<int> isDeleted,
      Value<int> createdAt,
      Value<String> hlcUpdatedAt,
      Value<String> originDeviceId,
      Value<int> rowid,
    });

class $$RoutingBatchesTableFilterComposer
    extends Composer<_$AppDatabase, $RoutingBatchesTable> {
  $$RoutingBatchesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get movesJson => $composableBuilder(
    column: $table.movesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isReverted => $composableBuilder(
    column: $table.isReverted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RoutingBatchesTableOrderingComposer
    extends Composer<_$AppDatabase, $RoutingBatchesTable> {
  $$RoutingBatchesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get movesJson => $composableBuilder(
    column: $table.movesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isReverted => $composableBuilder(
    column: $table.isReverted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RoutingBatchesTableAnnotationComposer
    extends Composer<_$AppDatabase, $RoutingBatchesTable> {
  $$RoutingBatchesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get movesJson =>
      $composableBuilder(column: $table.movesJson, builder: (column) => column);

  GeneratedColumn<int> get isReverted => $composableBuilder(
    column: $table.isReverted,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<String> get hlcUpdatedAt => $composableBuilder(
    column: $table.hlcUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originDeviceId => $composableBuilder(
    column: $table.originDeviceId,
    builder: (column) => column,
  );
}

class $$RoutingBatchesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RoutingBatchesTable,
          RoutingBatch,
          $$RoutingBatchesTableFilterComposer,
          $$RoutingBatchesTableOrderingComposer,
          $$RoutingBatchesTableAnnotationComposer,
          $$RoutingBatchesTableCreateCompanionBuilder,
          $$RoutingBatchesTableUpdateCompanionBuilder,
          (
            RoutingBatch,
            BaseReferences<_$AppDatabase, $RoutingBatchesTable, RoutingBatch>,
          ),
          RoutingBatch,
          PrefetchHooks Function()
        > {
  $$RoutingBatchesTableTableManager(
    _$AppDatabase db,
    $RoutingBatchesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RoutingBatchesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RoutingBatchesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RoutingBatchesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String> movesJson = const Value.absent(),
                Value<int> isReverted = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<String> hlcUpdatedAt = const Value.absent(),
                Value<String> originDeviceId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RoutingBatchesCompanion(
                id: id,
                description: description,
                movesJson: movesJson,
                isReverted: isReverted,
                isDeleted: isDeleted,
                createdAt: createdAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String description,
                required String movesJson,
                Value<int> isReverted = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                required int createdAt,
                required String hlcUpdatedAt,
                required String originDeviceId,
                Value<int> rowid = const Value.absent(),
              }) => RoutingBatchesCompanion.insert(
                id: id,
                description: description,
                movesJson: movesJson,
                isReverted: isReverted,
                isDeleted: isDeleted,
                createdAt: createdAt,
                hlcUpdatedAt: hlcUpdatedAt,
                originDeviceId: originDeviceId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RoutingBatchesTable, RoutingBatch>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $RoutingBatchesTable,
                    RoutingBatch
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RoutingBatchesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RoutingBatchesTable,
      RoutingBatch,
      $$RoutingBatchesTableFilterComposer,
      $$RoutingBatchesTableOrderingComposer,
      $$RoutingBatchesTableAnnotationComposer,
      $$RoutingBatchesTableCreateCompanionBuilder,
      $$RoutingBatchesTableUpdateCompanionBuilder,
      (
        RoutingBatch,
        BaseReferences<_$AppDatabase, $RoutingBatchesTable, RoutingBatch>,
      ),
      RoutingBatch,
      PrefetchHooks Function()
    >;
typedef $$WebSessionsTableCreateCompanionBuilder =
    WebSessionsCompanion Function({
      required String id,
      required int createdAt,
      required int lastSeenAt,
      Value<String> clientIp,
      Value<String> userAgent,
      Value<int> isRevoked,
      Value<int> rowid,
    });
typedef $$WebSessionsTableUpdateCompanionBuilder =
    WebSessionsCompanion Function({
      Value<String> id,
      Value<int> createdAt,
      Value<int> lastSeenAt,
      Value<String> clientIp,
      Value<String> userAgent,
      Value<int> isRevoked,
      Value<int> rowid,
    });

class $$WebSessionsTableFilterComposer
    extends Composer<_$AppDatabase, $WebSessionsTable> {
  $$WebSessionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientIp => $composableBuilder(
    column: $table.clientIp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get userAgent => $composableBuilder(
    column: $table.userAgent,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isRevoked => $composableBuilder(
    column: $table.isRevoked,
    builder: (column) => ColumnFilters(column),
  );
}

class $$WebSessionsTableOrderingComposer
    extends Composer<_$AppDatabase, $WebSessionsTable> {
  $$WebSessionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientIp => $composableBuilder(
    column: $table.clientIp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get userAgent => $composableBuilder(
    column: $table.userAgent,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isRevoked => $composableBuilder(
    column: $table.isRevoked,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$WebSessionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $WebSessionsTable> {
  $$WebSessionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get clientIp =>
      $composableBuilder(column: $table.clientIp, builder: (column) => column);

  GeneratedColumn<String> get userAgent =>
      $composableBuilder(column: $table.userAgent, builder: (column) => column);

  GeneratedColumn<int> get isRevoked =>
      $composableBuilder(column: $table.isRevoked, builder: (column) => column);
}

class $$WebSessionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WebSessionsTable,
          WebSession,
          $$WebSessionsTableFilterComposer,
          $$WebSessionsTableOrderingComposer,
          $$WebSessionsTableAnnotationComposer,
          $$WebSessionsTableCreateCompanionBuilder,
          $$WebSessionsTableUpdateCompanionBuilder,
          (
            WebSession,
            BaseReferences<_$AppDatabase, $WebSessionsTable, WebSession>,
          ),
          WebSession,
          PrefetchHooks Function()
        > {
  $$WebSessionsTableTableManager(_$AppDatabase db, $WebSessionsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WebSessionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WebSessionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WebSessionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> lastSeenAt = const Value.absent(),
                Value<String> clientIp = const Value.absent(),
                Value<String> userAgent = const Value.absent(),
                Value<int> isRevoked = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WebSessionsCompanion(
                id: id,
                createdAt: createdAt,
                lastSeenAt: lastSeenAt,
                clientIp: clientIp,
                userAgent: userAgent,
                isRevoked: isRevoked,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int createdAt,
                required int lastSeenAt,
                Value<String> clientIp = const Value.absent(),
                Value<String> userAgent = const Value.absent(),
                Value<int> isRevoked = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WebSessionsCompanion.insert(
                id: id,
                createdAt: createdAt,
                lastSeenAt: lastSeenAt,
                clientIp: clientIp,
                userAgent: userAgent,
                isRevoked: isRevoked,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WebSessionsTable, WebSession>(table),
                  BaseReferences<_$AppDatabase, $WebSessionsTable, WebSession>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$WebSessionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WebSessionsTable,
      WebSession,
      $$WebSessionsTableFilterComposer,
      $$WebSessionsTableOrderingComposer,
      $$WebSessionsTableAnnotationComposer,
      $$WebSessionsTableCreateCompanionBuilder,
      $$WebSessionsTableUpdateCompanionBuilder,
      (
        WebSession,
        BaseReferences<_$AppDatabase, $WebSessionsTable, WebSession>,
      ),
      WebSession,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$WorkspacesTableTableManager get workspaces =>
      $$WorkspacesTableTableManager(_db, _db.workspaces);
  $$ArchiveFoldersTableTableManager get archiveFolders =>
      $$ArchiveFoldersTableTableManager(_db, _db.archiveFolders);
  $$DocumentsTableTableManager get documents =>
      $$DocumentsTableTableManager(_db, _db.documents);
  $$ActionItemsTableTableManager get actionItems =>
      $$ActionItemsTableTableManager(_db, _db.actionItems);
  $$AttachmentsTableTableManager get attachments =>
      $$AttachmentsTableTableManager(_db, _db.attachments);
  $$TagsTableTableManager get tags => $$TagsTableTableManager(_db, _db.tags);
  $$DocumentTagsTableTableManager get documentTags =>
      $$DocumentTagsTableTableManager(_db, _db.documentTags);
  $$DocumentLinksTableTableManager get documentLinks =>
      $$DocumentLinksTableTableManager(_db, _db.documentLinks);
  $$DossiersTableTableManager get dossiers =>
      $$DossiersTableTableManager(_db, _db.dossiers);
  $$DossierRequirementsTableTableManager get dossierRequirements =>
      $$DossierRequirementsTableTableManager(_db, _db.dossierRequirements);
  $$AuditEntriesTableTableManager get auditEntries =>
      $$AuditEntriesTableTableManager(_db, _db.auditEntries);
  $$SavedPresetsTableTableManager get savedPresets =>
      $$SavedPresetsTableTableManager(_db, _db.savedPresets);
  $$PairedDevicesTableTableManager get pairedDevices =>
      $$PairedDevicesTableTableManager(_db, _db.pairedDevices);
  $$SyncChangelogsTableTableManager get syncChangelogs =>
      $$SyncChangelogsTableTableManager(_db, _db.syncChangelogs);
  $$SyncBlobQueuesTableTableManager get syncBlobQueues =>
      $$SyncBlobQueuesTableTableManager(_db, _db.syncBlobQueues);
  $$SyncConflictsTableTableManager get syncConflicts =>
      $$SyncConflictsTableTableManager(_db, _db.syncConflicts);
  $$SmartFoldersTableTableManager get smartFolders =>
      $$SmartFoldersTableTableManager(_db, _db.smartFolders);
  $$RoutingRulesTableTableManager get routingRules =>
      $$RoutingRulesTableTableManager(_db, _db.routingRules);
  $$FolderClassifierTermsTableTableManager get folderClassifierTerms =>
      $$FolderClassifierTermsTableTableManager(_db, _db.folderClassifierTerms);
  $$RoutingBatchesTableTableManager get routingBatches =>
      $$RoutingBatchesTableTableManager(_db, _db.routingBatches);
  $$WebSessionsTableTableManager get webSessions =>
      $$WebSessionsTableTableManager(_db, _db.webSessions);
}
