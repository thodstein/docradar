import 'dart:convert';

import 'package:drift/drift.dart' as d;
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../data/document_repository.dart';
import '../../../data/models.dart';
import '../domain/smart_folder_query.dart';

class ArchiveException implements Exception {
  const ArchiveException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Archive data layer: folder tree CRUD (cycle safe), document archiving and
/// moves, smart folders, legal-hold guards and closed-document auto-archive.
class ArchiveRepository {
  ArchiveRepository({required this.repo, Uuid? uuid})
    : _uuid = uuid ?? const Uuid();

  final VaultRepository repo;
  final Uuid _uuid;
  AppDatabase get db => repo.db;
  String get deviceId => repo.deviceId;
  String _hlc() => repo.clock.tick();
  int _nowMs() => DateTime.now().millisecondsSinceEpoch;

  Future<String> defaultWorkspaceId() => repo.defaultWorkspaceId();

  // ---------------------------------------------------------------------------
  // Folders
  // ---------------------------------------------------------------------------

  Future<List<ArchiveFolder>> allFolders({bool includeDeleted = false}) async {
    final rows = await db.select(db.archiveFolders).get();
    final out = rows.where((f) => includeDeleted || f.isDeleted == 0).toList();
    out.sort((a, b) {
      final c = a.sortOrder.compareTo(b.sortOrder);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  Future<ArchiveFolder?> folderById(String id) async =>
      (await db.select(db.archiveFolders)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();

  Future<ArchiveFolderTree> tree() async =>
      ArchiveFolderTreeBuilder.build(await allFolders());

  Future<ArchiveFolder> createFolder({
    String? id,
    required String name,
    String? parentId,
    String? workspaceId,
    String? description,
    String? icon,
    String? colorHex,
    bool isPinnedOffline = false,
    int sortOrder = 0,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty)
      throw const ArchiveException('Название папки не может быть пустым.');
    final ws = workspaceId ?? await defaultWorkspaceId();
    String? parent = parentId;
    if (parent != null && parent.isNotEmpty) {
      final p = await folderById(parent);
      if (p == null || p.isDeleted == 1) {
        throw const ArchiveException('Родительская папка не найдена.');
      }
      if (p.workspaceId != ws) {
        throw const ArchiveException(
          'Папка и родитель должны быть в одном пространстве.',
        );
      }
    } else {
      parent = null;
    }
    final folderId = id ?? _uuid.v4();
    final now = _nowMs();
    await db
        .into(db.archiveFolders)
        .insert(
          ArchiveFoldersCompanion.insert(
            id: folderId,
            workspaceId: ws,
            parentId: d.Value(parent),
            name: clean,
            description: d.Value(_empty(description)),
            icon: d.Value(_empty(icon)),
            colorHex: d.Value(_empty(colorHex)),
            isPinnedOffline: d.Value(isPinnedOffline ? 1 : 0),
            sortOrder: d.Value(sortOrder),
            hlcUpdatedAt: _hlc(),
            originDeviceId: deviceId,
            createdAt: now,
          ),
        );
    await _logFolder(folderId);
    return (await folderById(folderId))!;
  }

  Future<ArchiveFolder> updateFolder(
    String id, {
    String? name,
    String? parentId,
    bool clearParent = false,
    String? description,
    String? icon,
    String? colorHex,
    bool? isPinnedOffline,
    int? sortOrder,
  }) async {
    final existing = await folderById(id);
    if (existing == null || existing.isDeleted == 1) {
      throw const ArchiveException('Папка не найдена.');
    }
    final newName = name?.trim();
    if (name != null && newName!.isEmpty) {
      throw const ArchiveException('Название папки не может быть пустым.');
    }
    String? newParent = existing.parentId;
    if (clearParent) {
      newParent = null;
    } else if (parentId != null) {
      if (parentId == id) {
        throw const ArchiveException(
          'Папка не может быть родителем самой себе.',
        );
      }
      await _ensureNoCycle(id, parentId);
      final p = await folderById(parentId);
      if (p == null || p.isDeleted == 1) {
        throw const ArchiveException('Родительская папка не найдена.');
      }
      if (p.workspaceId != existing.workspaceId) {
        throw const ArchiveException(
          'Папка и родитель должны быть в одном пространстве.',
        );
      }
      newParent = parentId;
    }
    await (db.update(db.archiveFolders)..where((t) => t.id.equals(id))).write(
      ArchiveFoldersCompanion(
        name: newName == null ? const d.Value.absent() : d.Value(newName),
        parentId: d.Value(newParent),
        description: description == null
            ? const d.Value.absent()
            : d.Value(_empty(description)),
        icon: icon == null ? const d.Value.absent() : d.Value(_empty(icon)),
        colorHex: colorHex == null
            ? const d.Value.absent()
            : d.Value(_empty(colorHex)),
        isPinnedOffline: isPinnedOffline == null
            ? const d.Value.absent()
            : d.Value(isPinnedOffline ? 1 : 0),
        sortOrder: sortOrder == null
            ? const d.Value.absent()
            : d.Value(sortOrder),
        hlcUpdatedAt: d.Value(_hlc()),
        originDeviceId: d.Value(deviceId),
      ),
    );
    await _logFolder(id);
    return (await folderById(id))!;
  }

  Future<void> _ensureNoCycle(String folderId, String newParentId) async {
    final all = await allFolders(includeDeleted: true);
    final byId = {for (final f in all) f.id: f};
    var cursor = newParentId;
    final visited = <String>{};
    while (cursor.isNotEmpty) {
      if (cursor == folderId) {
        throw const ArchiveException(
          'Нельзя переместить папку внутрь собственной подпапки (циклическая ссылка).',
        );
      }
      if (!visited.add(cursor)) break;
      cursor = byId[cursor]?.parentId ?? '';
    }
  }

  Future<List<String>> _descendantIds(String id) async {
    final all = await allFolders();
    final out = <String>[];
    final queue = <String>[id];
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      for (final f in all.where((f) => f.parentId == current)) {
        if (!out.contains(f.id)) {
          out.add(f.id);
          queue.add(f.id);
        }
      }
    }
    return out;
  }

  Future<void> deleteFolder(String id, {bool recursive = false}) async {
    final folder = await folderById(id);
    if (folder == null || folder.isDeleted == 1) return;
    final direct = (await allFolders()).where((f) => f.parentId == id).toList();
    if (direct.isNotEmpty && !recursive) {
      throw const ArchiveException(
        'В папке есть подпапки. Удалите их или включите рекурсивное удаление.',
      );
    }
    final ids = [id, ...(recursive ? await _descendantIds(id) : <String>[])];
    for (final fid in ids.reversed) {
      final row = await folderById(fid);
      if (row == null || row.isDeleted == 1) continue;
      final docs = await (db.select(
        db.documents,
      )..where((t) => t.folderId.equals(fid))).get();
      for (final doc in docs) {
        await repo.setDocumentFolder(doc.id, row.parentId);
      }
      await (db.update(
        db.archiveFolders,
      )..where((t) => t.id.equals(fid))).write(
        ArchiveFoldersCompanion(
          isDeleted: const d.Value(1),
          hlcUpdatedAt: d.Value(_hlc()),
          originDeviceId: d.Value(deviceId),
        ),
      );
      await _logFolder(fid);
    }
  }

  /// Finds or creates a nested path and returns the leaf folder id.
  Future<String> ensureFolderPath(
    List<String> segments, {
    String? workspaceId,
    String? icon,
    String? colorHex,
  }) async {
    final clean = segments
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .map((e) => e.length > 80 ? e.substring(0, 80).trim() : e)
        .toList();
    if (clean.isEmpty) throw const ArchiveException('Пустой путь папки.');
    final ws = workspaceId ?? await defaultWorkspaceId();
    String? parentId;
    for (final segment in clean) {
      final siblings = (await allFolders()).where(
        (f) =>
            f.workspaceId == ws &&
            f.parentId == parentId &&
            f.name.toLowerCase() == segment.toLowerCase(),
      );
      if (siblings.isNotEmpty) {
        parentId = siblings.first.id;
      } else {
        final created = await createFolder(
          name: segment,
          parentId: parentId,
          workspaceId: ws,
          icon: parentId == null ? icon : null,
          colorHex: parentId == null ? colorHex : null,
        );
        parentId = created.id;
      }
    }
    return parentId!;
  }

  Future<void> _logFolder(String id) => repo.logSyncChange(
    'archive_folder',
    id,
    table: 'archive_folders',
    pk: ['id'],
    pkValues: [id],
  );

  // ---------------------------------------------------------------------------
  // Document moves / archive lifecycle
  // ---------------------------------------------------------------------------

  Future<void> moveDocumentToFolder(
    String docId,
    String? folderId, {
    bool? archived,
    String? auditEvent,
  }) async {
    final row = await (db.select(
      db.documents,
    )..where((t) => t.id.equals(docId))).getSingleOrNull();
    if (row == null || row.isDeleted == 1) {
      throw const ArchiveException('Документ не найден.');
    }
    if (folderId != null) {
      final f = await folderById(folderId);
      if (f == null || f.isDeleted == 1) {
        throw const ArchiveException('Целевая папка не найдена.');
      }
      if (f.workspaceId != row.workspaceId) {
        throw const ArchiveException(
          'Папка архива принадлежит другому пространству.',
        );
      }
    }
    final changes = DocumentsCompanion(
      folderId: d.Value(folderId),
      isArchived: archived == null
          ? const d.Value.absent()
          : d.Value(archived ? 1 : 0),
      archivedAt: archived == null
          ? const d.Value.absent()
          : d.Value(archived ? _nowMs() : null),
      statusOverride: archived == null
          ? const d.Value.absent()
          : d.Value(archived ? 'archived' : null),
    );
    await repo.patchDocument(
      docId,
      changes,
      auditEvent:
          auditEvent ?? (archived == true ? 'archived' : 'folder_changed'),
      auditPayload: {
        'folder_id': folderId,
        if (archived != null) 'is_archived': archived,
      },
    );
  }

  Future<void> moveFolderToOffline(String folderId, bool pinned) async {
    final ids = [folderId, ...await _descendantIds(folderId)];
    for (final id in ids) {
      final folder = await folderById(id);
      if (folder == null || folder.isDeleted == 1) continue;
      await (db.update(db.archiveFolders)..where((t) => t.id.equals(id))).write(
        ArchiveFoldersCompanion(
          isPinnedOffline: d.Value(pinned ? 1 : 0),
          hlcUpdatedAt: d.Value(_hlc()),
          originDeviceId: d.Value(deviceId),
        ),
      );
      await _logFolder(id);
      final docs = await (db.select(
        db.documents,
      )..where((t) => t.folderId.equals(id) & t.isDeleted.equals(0))).get();
      for (final doc in docs) {
        await repo.patchDocument(
          doc.id,
          DocumentsCompanion(isPinnedOffline: d.Value(pinned ? 1 : 0)),
          auditEvent: 'offline_pin_changed',
          auditPayload: {'is_pinned_offline': pinned, 'folder_id': folderId},
        );
      }
    }
  }

  Future<List<DocumentView>> smartFolderViews(
    SmartFolder smart, {
    List<DocumentView>? views,
    DateTime? now,
  }) async {
    final query = SmartFolderQuery.decode(smart.filterQueryJson);
    final all = views ?? await repo.loadAllViews();
    return all
        .where(
          (v) => v.doc.isDeleted == 0 && v.doc.workspaceId == smart.workspaceId,
        )
        .where((v) => query.matches(v, now: now))
        .toList();
  }

  // Smart folders CRUD
  Future<List<SmartFolder>> smartFolders({String? workspaceId}) async {
    final rows = await db.select(db.smartFolders).get();
    final out = rows
        .where(
          (s) =>
              s.isDeleted == 0 &&
              (workspaceId == null || s.workspaceId == workspaceId),
        )
        .toList();
    out.sort((a, b) {
      final c = a.sortOrder.compareTo(b.sortOrder);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    return out;
  }

  Future<SmartFolder> saveSmartFolder({
    String? id,
    String? workspaceId,
    required String name,
    required SmartFolderQuery query,
    String? icon,
    String? colorHex,
    int sortOrder = 0,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty)
      throw const ArchiveException('Название умной папки пустое.');
    final ws = workspaceId ?? await defaultWorkspaceId();
    final now = _nowMs();
    final sid = id ?? _uuid.v4();
    final existing = id == null
        ? null
        : await (db.select(
            db.smartFolders,
          )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null) {
      await db
          .into(db.smartFolders)
          .insert(
            SmartFoldersCompanion.insert(
              id: sid,
              workspaceId: ws,
              name: clean,
              icon: d.Value(_empty(icon)),
              colorHex: d.Value(_empty(colorHex)),
              filterQueryJson: jsonEncode(query.toJson()),
              sortOrder: d.Value(sortOrder),
              hlcUpdatedAt: _hlc(),
              originDeviceId: deviceId,
              updatedAt: now,
            ),
          );
    } else {
      await (db.update(db.smartFolders)..where((t) => t.id.equals(sid))).write(
        SmartFoldersCompanion(
          name: d.Value(clean),
          icon: d.Value(_empty(icon)),
          colorHex: d.Value(_empty(colorHex)),
          filterQueryJson: d.Value(jsonEncode(query.toJson())),
          sortOrder: d.Value(sortOrder),
          isDeleted: const d.Value(0),
          hlcUpdatedAt: d.Value(_hlc()),
          originDeviceId: d.Value(deviceId),
          updatedAt: d.Value(now),
        ),
      );
    }
    await repo.logSyncChange(
      'smart_folder',
      sid,
      table: 'smart_folders',
      pk: ['id'],
      pkValues: [sid],
    );
    return (await (db.select(
      db.smartFolders,
    )..where((t) => t.id.equals(sid))).getSingle());
  }

  Future<void> deleteSmartFolder(String id) async {
    await (db.update(db.smartFolders)..where((t) => t.id.equals(id))).write(
      SmartFoldersCompanion(
        isDeleted: const d.Value(1),
        hlcUpdatedAt: d.Value(_hlc()),
        originDeviceId: d.Value(deviceId),
      ),
    );
    await repo.logSyncChange(
      'smart_folder',
      id,
      table: 'smart_folders',
      pk: ['id'],
      pkValues: [id],
      operation: 'delete',
    );
  }

  /// Auto-archive closed documents (status done) after [afterDays].
  Future<int> autoArchiveClosedDocuments({
    int afterDays = 14,
    DateTime? now,
  }) async {
    if (afterDays <= 0) return 0;
    final current = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final cutoff = current - afterDays * 24 * 3600 * 1000;
    final rows =
        await (db.select(db.documents)..where(
              (t) =>
                  t.isDeleted.equals(0) &
                  t.isArchived.equals(0) &
                  t.statusOverride.equals('done'),
            ))
            .get();
    var count = 0;
    for (final doc in rows) {
      if (doc.updatedAt > cutoff) continue;
      if (doc.isLocked == 1) continue;
      await repo.archiveDocument(doc.id, folderId: doc.folderId);
      count++;
    }
    return count;
  }

  /// Attachments physically located in vault/tmp must not be exposed here;
  /// this helper only resolves visible root/descendant folder ids.
  Future<Set<String>> folderWithDescendants(String? folderId) async {
    if (folderId == null) return const {};
    return {folderId, ...await _descendantIds(folderId)};
  }

  static String? _empty(String? v) {
    final t = v?.trim();
    return t == null || t.isEmpty ? null : t;
  }
}
