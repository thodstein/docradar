import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart' show Variable;
import 'package:path/path.dart' as p;

import '../../data/document_repository.dart';
import '../../data/models.dart';
import '../../features/archive/data/archive_repository.dart';
import '../../features/archive/domain/bulk_import_state.dart';
import '../utils/safe_log.dart';
import 'deduplication_service.dart';

class BulkImportPreview {
  const BulkImportPreview({
    required this.rootPath,
    required this.files,
    required this.folders,
    required this.totalBytes,
    this.skippedUnsupported = 0,
  });

  final String rootPath;
  final List<BulkImportFileInfo> files;
  final List<String> folders;
  final int totalBytes;
  final int skippedUnsupported;

  int get fileCount => files.length;
}

class BulkImportFileInfo {
  const BulkImportFileInfo({
    required this.path,
    required this.relativePath,
    required this.sizeBytes,
  });
  final String path;
  final String relativePath;
  final int sizeBytes;
}

class BulkImportOptions {
  const BulkImportOptions({
    this.preserveStructure = true,
    this.autoSort = false,
    this.queueOcr = true,
    this.toArchive = false,
    this.workspaceId,
    this.rootFolderId,
    this.throttleDelay = Duration.zero,
  });

  final bool preserveStructure;
  final bool autoSort;
  final bool queueOcr;
  final bool toArchive;
  final String? workspaceId;
  final String? rootFolderId;
  final Duration throttleDelay;
}

/// Recursive, pause/cancel-aware folder import. Heavy hashing runs in
/// isolates, duplicates are skipped before encryption, optional subfolder
/// mirroring creates the archive tree and each created attachment can be
/// queued for OCR/auto-routing through callbacks.
class BulkImportService {
  BulkImportService({
    required this.repo,
    required this.archive,
    DeduplicationService? dedup,
    this.isWorkspaceAccessible,
  }) : dedup = dedup ?? const DeduplicationService();

  final VaultRepository repo;
  final ArchiveRepository archive;
  final DeduplicationService dedup;

  /// Locked private workspaces are invisible, so an identical file there must
  /// not be reported as a duplicate of a visible import.
  final bool Function(String workspaceId)? isWorkspaceAccessible;

  static const supportedExtensions = {
    'pdf',
    'jpg',
    'jpeg',
    'png',
    'webp',
    'bmp',
    'tif',
    'tiff',
    'txt',
    'md',
    'csv',
    'heic',
    'doc',
    'docx',
    'xls',
    'xlsx',
  };

  BulkImportPreview scanDirectory(
    Directory directory, {
    bool recursive = true,
  }) => _previewFromPayload(
    _scanDirectoryPayload(directory.absolute.path, recursive),
  );

  /// Runs the recursive directory scan in a background isolate so large
  /// folder trees never block the UI thread.
  Future<BulkImportPreview> scanDirectoryAsync(
    Directory directory, {
    bool recursive = true,
  }) async {
    final absolute = directory.absolute.path;
    final payload = await Isolate.run(
      () => _scanDirectoryPayload(absolute, recursive),
    );
    return _previewFromPayload(payload);
  }

  static BulkImportPreview _previewFromPayload(Map<String, dynamic> payload) {
    final rawFiles = (payload['files'] as List?) ?? const [];
    final files = [
      for (final raw in rawFiles)
        if (raw is Map)
          BulkImportFileInfo(
            path: raw['path'].toString(),
            relativePath: raw['relativePath'].toString(),
            sizeBytes: (raw['sizeBytes'] as num?)?.toInt() ?? 0,
          ),
    ];
    return BulkImportPreview(
      rootPath: payload['rootPath'].toString(),
      files: files,
      folders: {
        for (final f in (payload['folders'] as List?) ?? const []) f.toString(),
      }.toList(),
      totalBytes: (payload['totalBytes'] as num?)?.toInt() ?? 0,
      skippedUnsupported: (payload['skippedUnsupported'] as num?)?.toInt() ?? 0,
    );
  }

  Future<BulkImportState> importDirectory(
    Directory directory, {
    BulkImportOptions options = const BulkImportOptions(),
    BulkImportControl? control,
    void Function(BulkImportState state)? onProgress,
    Future<void> Function(String documentId, String attachmentId)?
    onFileImported,
  }) async {
    final token = control ?? BulkImportControl();
    var state = BulkImportState(
      status: BulkImportStatus.scanning,
      message: 'Сканирование папки…',
    );
    onProgress?.call(state);
    final preview = await scanDirectoryAsync(directory);
    final workspaceId =
        options.workspaceId ?? await archive.defaultWorkspaceId();
    final rootFolderId = options.rootFolderId;
    var state1 = state.copyWith(
      status: BulkImportStatus.importing,
      totalFiles: preview.fileCount,
      totalBytes: preview.totalBytes,
      message: 'Найдено файлов: ${preview.fileCount}',
    );
    onProgress?.call(state1);
    final folderCache = <String, String>{'': rootFolderId ?? ''};
    Future<String> folderForRelativeDir(String relDir) async {
      final clean = relDir
          .replaceAll('\\', '/')
          .replaceAll(RegExp(r'^/+|/+$'), '');
      if (clean.isEmpty) return rootFolderId ?? '';
      if (!options.preserveStructure &&
          rootFolderId != null &&
          rootFolderId.isNotEmpty) {
        return rootFolderId;
      }
      if (folderCache.containsKey(clean)) return folderCache[clean]!;
      final parentRel = p.posix.dirname(clean);
      final parentId = parentRel == '.' || parentRel.isEmpty
          ? (rootFolderId ?? '')
          : await folderForRelativeDir(parentRel);
      final parentSegments = parentId.isEmpty
          ? <String>[]
          : await _segmentsForFolder(parentId);
      final id = await archive.ensureFolderPath(
        options.preserveStructure
            ? [...parentSegments, p.posix.basename(clean)]
            : [p.posix.basename(clean)],
        workspaceId: workspaceId,
      );
      folderCache[clean] = id;
      return id;
    }

    var processed = 0;
    var imported = 0;
    var duplicates = 0;
    var failed = 0;
    var createdFolders = 0;
    final createdDocIds = <String>[];
    final existingFoldersBefore = (await archive.allFolders()).length;
    try {
      for (final info in preview.files) {
        // Cooperative pause/cancel between files (never mid-SQL).
        while (token.isPaused && !token.isCancelled) {
          final paused = state1.copyWith(
            status: BulkImportStatus.paused,
            processedFiles: processed,
            importedFiles: imported,
            duplicateFiles: duplicates,
            failedFiles: failed,
            createdFolders: createdFolders,
            createdDocumentIds: List.of(createdDocIds),
            currentRelativePath: info.relativePath,
            message: 'Пауза',
          );
          onProgress?.call(paused);
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
        if (token.isCancelled) break;
        await _maybeThrottle(options.throttleDelay);
        final file = File(info.path);
        String? orphanDocId;
        try {
          final sha = await dedup.hashFile(file);
          final existing = await repo.db
              .customSelect(
                'SELECT a.document_id, d.workspace_id FROM attachments a '
                'JOIN documents d ON d.id = a.document_id '
                'WHERE a.sha256_hash = ? AND a.is_deleted = 0 '
                'AND d.is_deleted = 0',
                variables: [Variable.withString(sha)],
              )
              .get();
          final visibleDuplicate = existing.any((row) {
            final ws = (row.data['workspace_id'] ?? '').toString();
            return isWorkspaceAccessible?.call(ws) ?? true;
          });
          if (visibleDuplicate) {
            duplicates++;
            processed++;
            continue;
          }
          String folderId = rootFolderId ?? '';
          final relDir = p.posix
              .dirname(info.relativePath)
              .replaceAll('\\', '/');
          if (relDir != '.' && relDir.isNotEmpty) {
            folderId = await folderForRelativeDir(relDir);
          }
          final name = p.basename(info.path);
          final title = _titleFromFilename(name);
          final doc = await repo.createDocument(
            DocumentDraft(
              workspaceId: workspaceId,
              docType: 'standard',
              title: title,
              folderId: folderId.isEmpty ? null : folderId,
              isArchived: options.toArchive,
              statusOverride: options.toArchive ? 'archived' : null,
              archivedAt: options.toArchive ? DateTime.now() : null,
              physicalStatus: 'digital_only',
              isInbox: false,
              customFields: {
                'imported_relative_path': info.relativePath,
                if (options.toArchive && relDir != '.' && relDir.isNotEmpty)
                  'archive_folder_path': relDir,
              },
            ),
            isInbox: false,
          );
          orphanDocId = doc.id;
          final added = await repo.addAttachmentFile(
            doc.id,
            file,
            filename: name,
            mimeType: VaultRepository.guessMimeType(name),
            // Only hidden (locked private workspace) rows remain in `existing`;
            // they must not block or fail the visible import.
            skipDuplicateCheck: existing.isNotEmpty,
          );
          if (added.attachment == null) {
            try {
              await repo.purgeDocument(doc.id);
              orphanDocId = null;
            } catch (_) {
              rethrow;
            }
            failed++;
          } else {
            orphanDocId = null;
            imported++;
            createdDocIds.add(doc.id);
            try {
              await onFileImported?.call(doc.id, added.attachment!.id);
            } catch (e) {
              SafeLog.warn(
                'Bulk import post-hook failed: ${e.runtimeType}',
                name: 'archive',
              );
            }
          }
        } catch (e) {
          if (orphanDocId != null) {
            try {
              await repo.purgeDocument(orphanDocId);
            } catch (_) {}
          }
          SafeLog.warn(
            'Bulk import file failed: ${e.runtimeType}',
            name: 'archive',
          );
          failed++;
        }
        processed++;
        final afterFolders = (await archive.allFolders()).length;
        createdFolders = (afterFolders - existingFoldersBefore).clamp(0, 99999);
        state1 = state1.copyWith(
          status: BulkImportStatus.importing,
          processedFiles: processed,
          importedFiles: imported,
          duplicateFiles: duplicates,
          failedFiles: failed,
          createdFolders: createdFolders,
          createdDocumentIds: List.of(createdDocIds),
          currentRelativePath: info.relativePath,
          message: 'Импорт: $processed из ${preview.fileCount}',
        );
        onProgress?.call(state1);
      }
      final finalStatus = token.isCancelled
          ? BulkImportStatus.cancelled
          : BulkImportStatus.done;
      final finalState = state1.copyWith(
        status: finalStatus,
        processedFiles: processed,
        importedFiles: imported,
        duplicateFiles: duplicates,
        failedFiles: failed,
        createdFolders: createdFolders,
        createdDocumentIds: List.of(createdDocIds),
        message: finalStatus == BulkImportStatus.cancelled
            ? 'Импорт отменён: добавлено $imported, дубликатов $duplicates.'
            : 'Импорт завершён: добавлено $imported, дубликатов $duplicates, ошибок $failed.',
      );
      onProgress?.call(finalState);
      return finalState;
    } finally {
      // Caller owns original directory; only isolation temp files (if any)
      // are cleaned by the repository. Nothing is written into source dirs.
    }
  }

  static List<String> splitAll(String relDir) => relDir
      .replaceAll('\\', '/')
      .split('/')
      .where((e) => e.trim().isNotEmpty)
      .toList();

  Future<List<String>> _segmentsForFolder(String folderId) async {
    final folders = await archive.allFolders();
    final byId = {for (final f in folders) f.id: f};
    final out = <String>[];
    var current = byId[folderId];
    final visited = <String>{};
    while (current != null && visited.add(current.id)) {
      out.insert(0, current.name);
      current = current.parentId == null ? null : byId[current.parentId];
    }
    return out;
  }

  static String _titleFromFilename(String filename) {
    var base = p
        .basenameWithoutExtension(filename)
        .replaceAll(RegExp(r'[_\s]+'), ' ')
        .trim();
    if (base.isEmpty) return filename;
    if (base.length > 90) base = base.substring(0, 90).trim();
    return base[0].toUpperCase() + base.substring(1);
  }

  Future<void> _maybeThrottle(Duration delay) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
  }
}

/// Top-level isolate entry point: scans [absolutePath] and returns only plain
/// Dart primitives (map/list/string/int) so it is safe to send across isolates.
Map<String, dynamic> _scanDirectoryPayload(
  String absolutePath,
  bool recursive,
) {
  final directory = Directory(absolutePath);
  if (!directory.existsSync()) {
    throw const ArchiveException('Выбранная папка не найдена.');
  }
  final root = p.normalize(directory.absolute.path);
  final files = <Map<String, Object>>[];
  final folders = <String>{};
  var totalBytes = 0;
  var skipped = 0;
  final entities = directory.listSync(recursive: recursive, followLinks: false);
  for (final entity in entities) {
    if (entity is! File) continue;
    final rel = p.relative(entity.path, from: root).replaceAll('\\', '/');
    if (rel.startsWith('..')) continue;
    // Skip hidden files and anything inside hidden service/system folders
    // (.git, .svn, .Trash, .thumbnails, ...).
    if (rel.split('/').any((segment) => segment.startsWith('.'))) continue;
    final name = p.basename(entity.path);
    final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
    if (!BulkImportService.supportedExtensions.contains(ext)) {
      skipped++;
      continue;
    }
    final size = entity.lengthSync();
    files.add({'path': entity.path, 'relativePath': rel, 'sizeBytes': size});
    totalBytes += size;
    final dirRel = p.dirname(rel).replaceAll('\\', '/');
    if (dirRel != '.' && dirRel.isNotEmpty) {
      final parts = dirRel.split('/');
      for (var i = 1; i <= parts.length; i++) {
        folders.add(parts.take(i).join('/'));
      }
    }
  }
  files.sort(
    (a, b) =>
        a['relativePath'].toString().compareTo(b['relativePath'].toString()),
  );
  final sortedFolders = folders.toList()..sort();
  return {
    'rootPath': root,
    'files': files,
    'folders': sortedFolders,
    'totalBytes': totalBytes,
    'skippedUnsupported': skipped,
  };
}
