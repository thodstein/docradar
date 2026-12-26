import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;

import '../core/app_version.dart';
import '../core/archive/on_demand/page_preview_server.dart';
import '../core/calendar/financial_calendar.dart';
import '../core/calendar/traffic_light_evaluator.dart';
import '../core/crypto/drb1.dart';
import '../core/crypto/vault_manager.dart';
import '../core/documents/requisites_formatter.dart';
import '../core/pdf/bundle_models.dart';
import '../data/document_repository.dart';
import '../data/models.dart';
import '../core/web_server/web_api_backend.dart';
import '../features/archive/data/archive_repository.dart';
import '../features/archive/domain/smart_folder_query.dart';
import '../services/export_service.dart';
import '../services/pdf_render_service.dart';

/// Real implementation of [WebApiBackend] on top of the unlocked vault.
class WebVaultBackend implements WebApiBackend {
  WebVaultBackend({
    required this.repo,
    required this.vault,
    required this.deviceName,
    required this.schemaVersion,
    this.idleTimeoutMinutes,
    this.onImported,
    this.isVisible,
    this.isWorkspaceAccessible,
    this.canUpload,
    this.releasesProvider,
  }) : exportService = ExportService(repo: repo);

  final VaultRepository repo;
  final VaultManager vault;
  final String deviceName;
  final int schemaVersion;
  final int Function()? idleTimeoutMinutes;

  /// Privacy gate for locked private workspaces (same rule as the desktop UI).
  final bool Function(DocumentView view)? isVisible;
  final bool Function(String workspaceId)? isWorkspaceAccessible;
  final bool Function()? canUpload;
  final ExportService exportService;

  bool _visible(DocumentView v) =>
      v.doc.isDeleted == 0 && (isVisible?.call(v) ?? true);

  Future<bool> _canAccessDocument(String id) async {
    final view = await repo.loadView(id);
    return view != null && _visible(view);
  }

  Future<bool> _canAccessBlob(String blobUuid) async {
    final rows = await (repo.db.select(
      repo.db.attachments,
    )..where((t) => t.blobUuid.equals(blobUuid))).get();
    for (final row in rows) {
      if (row.isDeleted != 0) continue;
      if (await _canAccessDocument(row.documentId)) return true;
    }
    return false;
  }

  /// Called after a browser upload created a document + attachment so the
  /// app can refresh views and run OCR/AutoRouter asynchronously.
  final void Function(String documentId, String attachmentId)? onImported;

  /// Supplies public GitHub Releases metadata from the controller (cached or
  /// freshly fetched on the PC). Never exposes vault keys or document data.
  final Future<Map<String, dynamic>> Function(bool refresh)? releasesProvider;

  @override
  bool get isReady => vault.isUnlocked && vault.meta != null;

  @override
  Uint8List get dek => vault.dek;

  @override
  Map<String, dynamic> vaultMeta() {
    final meta = vault.meta;
    if (meta == null) {
      throw StateError('Хранилище ещё не создано.');
    }
    return {
      'vault_id': meta.vaultId,
      'schema_version': meta.schemaVersion,
      'salt_b64': meta.saltB64,
      'kdf': meta.kdf.toJson(),
      'wrapped_dek': meta.wrappedDek.toJson(),
      'vault_kcv': meta.vaultKcv,
      'device_name': deviceName,
      'idle_timeout_minutes': idleTimeoutMinutes?.call() ?? 10,
    };
  }

  static String printableName(String filename) {
    final base = p
        .basenameWithoutExtension(filename)
        .replaceAll(RegExp(r'[_\s]+'), ' ');
    final trimmed = base.trim();
    return trimmed.isEmpty ? filename : trimmed;
  }

  Map<String, dynamic> _docSummary(DocumentView v, {String? folderName}) => {
    'id': v.id,
    'title': v.title,
    'doc_type': v.doc.docType,
    'doc_type_title': v.docTypeRu,
    'doc_number': v.doc.docNumber,
    'issuer': v.doc.issuer,
    'owner_name': v.doc.ownerName,
    'category': v.doc.category,
    'notes': v.doc.notes,
    'issue_date': v.doc.issueDate,
    'due_date': v.effectiveDueDate?.millisecondsSinceEpoch ?? v.doc.dueDate,
    'status': v.traffic.status.name,
    'status_label': v.traffic.status.shortLabelRu,
    'days_left': v.daysLeft,
    'is_inbox': v.isInbox,
    'is_archived': v.doc.isArchived == 1,
    'folder_id': v.doc.folderId,
    'folder_name': folderName,
    'cost_amount': v.effectiveCost,
    'cost_currency': v.effectiveCurrency,
    'tags': [for (final t in v.tags) t.name],
    'attachments_count': v.attachments.where((a) => a.isDeleted == 0).length,
    'has_signature': v.attachments.any(
      (a) =>
          a.isDeleted == 0 &&
          (a.role == 'signature' || (a.parentAttachmentId ?? '').isNotEmpty),
    ),
    'physical_location': v.doc.physicalLocation,
    'inventory_code': v.doc.inventoryCode,
    'physical_status': v.doc.physicalStatus,
    'updated_at': v.doc.updatedAt,
  };

  Future<Map<String, String>> _folderNames() async {
    final rows = await (repo.db.select(
      repo.db.archiveFolders,
    )..where((t) => t.isDeleted.equals(0))).get();
    return {
      for (final f in rows)
        if (isWorkspaceAccessible?.call(f.workspaceId) ?? true) f.id: f.name,
    };
  }

  @override
  Future<Map<String, dynamic>> bootstrap() async {
    final views = await repo.loadAllViews();
    final active = views.where(_visible).toList(growable: false);
    final folderMap = await _folderNames();
    final folders = await (repo.db.select(
      repo.db.archiveFolders,
    )..where((t) => t.isDeleted.equals(0))).get();
    final smartRows = await (repo.db.select(
      repo.db.smartFolders,
    )..where((t) => t.isDeleted.equals(0))).get();
    final workspaces = await repo.workspaces();
    var overdue = 0;
    var critical = 0;
    var warning = 0;
    var inProgress = 0;
    var ok = 0;
    var done = 0;
    var archived = 0;
    var inbox = 0;
    for (final v in active) {
      switch (v.traffic.status.name) {
        case 'overdue':
          overdue++;
        case 'critical':
          critical++;
        case 'warning':
          warning++;
        case 'inProgress':
          inProgress++;
        case 'ok':
        case 'perpetual':
          ok++;
        case 'done':
          done++;
        case 'archived':
          archived++;
      }
      if (v.isInbox) inbox++;
    }
    final smartFoldersJson = <Map<String, dynamic>>[];
    for (final sf in smartRows) {
      if (!(isWorkspaceAccessible?.call(sf.workspaceId) ?? true)) continue;
      final q = SmartFolderQuery.decode(sf.filterQueryJson);
      final docIds = [
        for (final v in active)
          if (v.doc.workspaceId == sf.workspaceId &&
              q.matches(v, now: repo.today))
            v.id,
      ];
      smartFoldersJson.add({
        'id': sf.id,
        'name': sf.name,
        'icon': sf.icon,
        'workspace_id': sf.workspaceId,
        'doc_ids': docIds,
        'count': docIds.length,
      });
    }
    final finInputs = <FinancialCalendarInput>[
      for (final v in active)
        if (v.effectiveDueDate != null)
          FinancialCalendarInput(
            documentId: v.id,
            title: v.title,
            category: v.doc.category ?? '',
            dueDate: v.effectiveDueDate!,
            costAmount: v.effectiveCost,
            costCurrency: v.effectiveCurrency,
            isDeleted: v.doc.isDeleted != 0,
            isArchived: v.isArchived,
            isDone: v.traffic.status == TrafficStatus.done,
          ),
    ];
    final finWindows = FinancialCalendar.compute(finInputs, today: repo.today);
    Map<String, double> toCostMap(int days) {
      final w = finWindows.firstWhere((e) => e.days == days);
      return {for (final t in w.totals) t.currency: t.amount};
    }
    final sorted = [...active]
      ..sort((a, b) {
        final byDays = a.daysLeft.compareTo(b.daysLeft);
        return byDays != 0 ? byDays : a.title.compareTo(b.title);
      });
    return {
      'vault': {
        'id': vault.vaultId,
        'schema_version': schemaVersion,
        'device_name': deviceName,
      },
      'workspaces': [
        for (final w in workspaces)
          if (w.isDeleted == 0 && (isWorkspaceAccessible?.call(w.id) ?? true))
            {'id': w.id, 'name': w.name},
      ],
      'folders': [
        for (final f in folders)
          if (isWorkspaceAccessible?.call(f.workspaceId) ?? true)
            {
              'id': f.id,
              'name': f.name,
              'parent_id': f.parentId,
              'workspace_id': f.workspaceId,
            },
      ],
      'smart_folders': smartFoldersJson,
      'upcoming_costs': {
        'days_30': toCostMap(30),
        'days_90': toCostMap(90),
        'days_365': toCostMap(365),
      },
      'stats': {
        'total': active.length,
        'overdue': overdue,
        'critical': critical,
        'warning': warning,
        'in_progress': inProgress,
        'ok': ok,
        'done': done,
        'archived': archived,
        'inbox': inbox,
      },
      'documents': [
        for (final v in sorted)
          _docSummary(v, folderName: folderMap[v.doc.folderId]),
      ],
      'generated_at': DateTime.now().millisecondsSinceEpoch,
    };
  }

  @override
  Future<List<Map<String, dynamic>>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final views = await repo.loadAllViews();
    final active = views.where(_visible).toList();
    final folderMap = await _folderNames();
    final lower = q.toLowerCase().replaceAll('ё', 'е');
    final byQuery = await repo.filterViews(
      active,
      DocumentFilter(query: q, includeDone: true, includeArchived: true),
    );
    final lowerFolderIds = folderMap.entries
        .where(
          (e) => e.value.toLowerCase().replaceAll('ё', 'е').contains(lower),
        )
        .map((e) => e.key)
        .toSet();
    final ids = {for (final v in byQuery) v.id};
    if (lowerFolderIds.isNotEmpty) {
      for (final v in active) {
        if (lowerFolderIds.contains(v.doc.folderId)) ids.add(v.id);
      }
    }
    final snippetHits = await repo.db.ftsSearchSnippets(q);
    final snippetByDoc = <String, String>{};
    for (final h in snippetHits) {
      snippetByDoc.putIfAbsent(h.documentId, () => h.snippet);
    }
    final result = <Map<String, dynamic>>[];
    for (final v in active) {
      if (!ids.contains(v.id)) continue;
      final item = _docSummary(v, folderName: folderMap[v.doc.folderId]);
      final snippet = snippetByDoc[v.id];
      if (snippet != null && snippet.isNotEmpty) {
        item['snippet'] = snippet;
      }
      result.add(item);
      if (result.length >= 60) break;
    }
    return result;
  }

  @override
  Future<Map<String, dynamic>?> documentDetail(String id) async {
    final view = await repo.loadView(id);
    if (view == null || !_visible(view)) return null;
    final folderMap = await _folderNames();
    final attachments = <Map<String, dynamic>>[];
    final ocrParts = <String>[];
    for (final a in view.attachments.where((a) => a.isDeleted == 0)) {
      final ocr = (await repo.readOcrText(a)) ?? '';
      if (ocr.trim().isNotEmpty) ocrParts.add(ocr.trim());
      attachments.add({
        'id': a.id,
        'filename': a.originalFilename,
        'mime_type': a.mimeType,
        'role': a.role,
        'parent_attachment_id': a.parentAttachmentId,
        'size_bytes': a.sizeBytes,
        'page_count': a.pageCount,
        'ocr_status': a.ocrStatus,
        'ocr_text': ocr,
        'is_signature':
            a.role == 'signature' || (a.parentAttachmentId ?? '').isNotEmpty,
        'blob_uuid': a.blobUuid,
      });
    }
    Map<String, dynamic> customFields = const {};
    try {
      final decoded = jsonDecode(view.doc.customFieldsJson);
      if (decoded is Map) {
        customFields = decoded.cast<String, dynamic>();
      }
    } catch (_) {}
    final links = <Map<String, dynamic>>[];
    for (final l in view.links.where((l) => l.isDeleted == 0)) {
      // Never expose IDs of documents in locked private workspaces.
      if (!await _canAccessDocument(l.sourceDocId)) continue;
      if (!await _canAccessDocument(l.targetDocId)) continue;
      links.add({
        'id': l.id,
        'type': l.linkType,
        'source': l.sourceDocId,
        'target': l.targetDocId,
      });
    }
    return {
      ..._docSummary(view, folderName: folderMap[view.doc.folderId]),
      'custom_fields': customFields,
      'action_items': [
        for (final a in view.actionItems.where((a) => a.isDeleted == 0))
          {
            'id': a.id,
            'number': a.itemNumber,
            'description': a.description,
            'status': a.status,
            'due_date': a.dueDate,
            'assignee': a.assignee,
          },
      ],
      'links': links,
      'attachments': attachments,
      'ocr_text': ocrParts.join('\n\n'),
      'parent_version_id': view.doc.parentVersionId,
      'requisites_line': RequisitesFormatter.format(
        docType: view.doc.docType,
        title: view.title,
        docNumber: view.doc.docNumber,
        issueDate: view.doc.issueDate == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(view.doc.issueDate!),
        issuer: view.doc.issuer,
        dueDate: view.effectiveDueDate,
      ),
    };
  }

  @override
  Future<Uint8List?> encryptedBlob(String blobUuid) async {
    if (!await _canAccessBlob(blobUuid)) return null;
    final file = repo.blobs.blobFile(blobUuid);
    if (!file.existsSync()) return null;
    return file.readAsBytes();
  }

  @override
  Future<WebPagePreview?> pagePreview(
    String blobUuid,
    int pageIndex, {
    int dpi = 120,
    String format = 'webp',
  }) async {
    if (!await _canAccessBlob(blobUuid)) return null;
    final result = await PagePreviewServer.render(
      repo: repo,
      blobUuid: blobUuid,
      pageIndex: pageIndex,
      dpi: dpi,
      format: format,
    );
    if (result == null) return null;
    return WebPagePreview(bytes: result.bytes, mimeType: result.mimeType);
  }

  @override
  Future<Map<String, dynamic>> importEncrypted(WebUploadRequest upload) async {
    if (canUpload?.call() == false) {
      throw const FormatException('Загрузка недоступна в режиме показа.');
    }
    final target = repo.blobs.blobFile(upload.blobUuid);
    if (target.existsSync()) {
      throw const FormatException(
        'Файл с таким идентификатором уже существует.',
      );
    }
    if (!Drb1ChunkCipher.looksLikeDrb1(upload.encryptedBlob)) {
      throw const FormatException('Загруженный файл не имеет формата DRB1.');
    }
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(upload.sha256)) {
      throw const FormatException('Некорректная контрольная сумма SHA-256.');
    }
    if (upload.sizeBytes > 0 &&
        upload.sizeBytes != upload.encryptedBlob.length) {
      throw const FormatException('Размер зашифрованного файла не совпадает.');
    }
    try {
      final nonce = base64Decode(upload.nonceB64);
      if (nonce.length != 12 ||
          !_bytesEqual(nonce, upload.encryptedBlob.sublist(4, 16))) {
        throw const FormatException('Некорректный nonce DRB1.');
      }
    } catch (_) {
      throw const FormatException('Некорректный nonce DRB1.');
    }
    // Verify that the uploaded ciphertext decrypts with the vault DEK and
    // matches the browser-computed plaintext hash before storing it.
    Uint8List plain;
    try {
      plain = await Drb1ChunkCipher.decrypt(
        upload.encryptedBlob,
        repo.dek,
        upload.blobUuid,
      );
    } catch (_) {
      throw const FormatException('Не удалось расшифровать DRB1-блоб.');
    }
    var pageCount = 1;
    try {
      if (upload.plainBytes > 0 && plain.length != upload.plainBytes) {
        throw const FormatException(
          'Размер расшифрованного файла не совпадает.',
        );
      }
      final actualSha = sha256.convert(plain).toString();
      if (actualSha.toLowerCase() != upload.sha256.toLowerCase()) {
        throw const FormatException('Контрольная сумма файла не совпадает.');
      }
      if (upload.mimeType == 'application/pdf' ||
          upload.filename.toLowerCase().endsWith('.pdf')) {
        try {
          final pages = await PdfRenderService.pdfPageCount(plain);
          if (pages > 0) pageCount = pages;
        } catch (_) {}
      }
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
    final requestedFolder = (upload.folderId ?? '').trim();
    String? folderId;
    String? folderWorkspaceId;
    if (requestedFolder.isNotEmpty) {
      final exists = await (repo.db.select(
        repo.db.archiveFolders,
      )..where((t) => t.id.equals(requestedFolder))).getSingleOrNull();
      if (exists == null ||
          exists.isDeleted != 0 ||
          !(isWorkspaceAccessible?.call(exists.workspaceId) ?? true)) {
        throw const FormatException('Выбранная папка недоступна.');
      }
      folderId = requestedFolder;
      folderWorkspaceId = exists.workspaceId;
    }
    final dir = repo.blobs.blobsDir;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final part = File(
      '${target.path}.${DateTime.now().microsecondsSinceEpoch}.part',
    );
    try {
      await part.writeAsBytes(upload.encryptedBlob, flush: true);
      // Re-check right before publish to close the concurrent-upload race.
      if (target.existsSync()) {
        throw const FormatException(
          'Файл с таким идентификатором уже существует.',
        );
      }
      await part.rename(target.path);
    } catch (_) {
      try {
        if (part.existsSync()) part.deleteSync();
      } catch (_) {}
      rethrow;
    }
    String? docId;
    try {
      final created = await repo.createDocument(
        DocumentDraft(
          docType: 'standard',
          title: printableName(upload.filename),
          folderId: folderId,
          workspaceId: folderWorkspaceId,
          isInbox: folderId == null,
          isArchived: folderId != null,
        ),
        isInbox: folderId == null,
      );
      docId = created.id;
      final added = await repo.addEncryptedBlobAttachment(
        created.id,
        blobUuid: upload.blobUuid,
        filename: upload.filename,
        mimeType: upload.mimeType,
        nonceB64: upload.nonceB64,
        sha256: upload.sha256,
        sizeBytes: upload.encryptedBlob.length,
        plainBytes: upload.plainBytes,
        pageCount: pageCount,
        // The blob is already stored in the primary vault's blob directory.
        syncedToPrimary: true,
      );
      final att = added.attachment;
      if (att == null) throw StateError('Не удалось создать вложение.');
      onImported?.call(created.id, att.id);
      return {'document_id': created.id, 'attachment_id': att.id};
    } catch (_) {
      try {
        if (docId != null) await repo.purgeDocument(docId);
      } catch (_) {}
      try {
        if (target.existsSync()) target.deleteSync();
      } catch (_) {}
      rethrow;
    }
  }

  @override
  Future<WebExportFile?> exportBundle({
    required List<String> documentIds,
    required String format,
    String? password,
  }) async {
    final views = <DocumentView>[];
    for (final id in documentIds) {
      final v = await repo.loadView(id);
      if (v != null && _visible(v)) views.add(v);
    }
    if (views.isEmpty) return null;
    if (format == 'zip') {
      final bytes = await exportService.buildBundleZip(
        views,
        title: 'Пакет документов',
        password: password,
      );
      return WebExportFile(
        bytes: bytes,
        filename: 'DocRadar_package.zip',
        mimeType: 'application/zip',
      );
    }
    final built = await exportService.buildBundle(
      views,
      options: const BundlePdfOptions(
        title: 'Пакет документов',
        includeTitlePage: true,
        includeToc: true,
      ),
    );
    return WebExportFile(
      bytes: built.result.bytes,
      filename: 'DocRadar_package.pdf',
      mimeType: 'application/pdf',
    );
  }

  @override
  Future<Map<String, dynamic>> releases({bool refresh = false}) async {
    final provider = releasesProvider;
    if (provider == null) {
      return const <String, dynamic>{
        'current_version': appVersionName,
        'current_build': appVersionCode,
        'repo': 'thodstein/docradar',
        'releases': <Map<String, dynamic>>[],
        'update_available': false,
      };
    }
    return provider(refresh);
  }

  @override
  Future<Map<String, dynamic>> createFolder({
    required String name,
    String? parentId,
  }) async {
    if (canUpload != null && !canUpload!()) {
      throw const FormatException('folder_creation_forbidden');
    }
    final clean = name.trim();
    if (clean.isEmpty) throw const FormatException('empty_folder_name');
    final archiveRepo = ArchiveRepository(repo: repo);
    String? wsId;
    if (parentId != null && parentId.isNotEmpty) {
      final parent = await archiveRepo.folderById(parentId);
      if (parent == null || parent.isDeleted != 0) {
        throw const FormatException('parent_folder_not_found');
      }
      if (!(isWorkspaceAccessible?.call(parent.workspaceId) ?? true)) {
        throw const FormatException('workspace_locked');
      }
      wsId = parent.workspaceId;
    }
    final created = await archiveRepo.createFolder(
      name: clean,
      parentId: parentId,
      workspaceId: wsId,
    );
    return {
      'id': created.id,
      'name': created.name,
      'parent_id': created.parentId,
      'workspace_id': created.workspaceId,
    };
  }

  @override
  Future<Map<String, dynamic>> moveDocument({
    required String documentId,
    String? folderId,
    bool? isArchived,
  }) async {
    if (canUpload != null && !canUpload!()) {
      throw const FormatException('move_forbidden');
    }
    final view = await repo.loadView(documentId);
    if (view == null || !_visible(view)) {
      throw const FormatException('document_not_found');
    }
    if (view.doc.isLocked == 1) {
      throw const FormatException('legal_hold');
    }
    final archiveRepo = ArchiveRepository(repo: repo);
    if (folderId != null && folderId.isNotEmpty) {
      final target = await archiveRepo.folderById(folderId);
      if (target == null ||
          target.isDeleted != 0 ||
          target.workspaceId != view.doc.workspaceId) {
        throw const FormatException('folder_not_found');
      }
    }
    await archiveRepo.moveDocumentToFolder(
      documentId,
      folderId,
      archived: isArchived,
    );
    return {
      'ok': true,
      'document_id': documentId,
      'folder_id': folderId,
      if (isArchived != null) 'is_archived': isArchived,
    };
  }

  @override
  Future<Map<String, dynamic>> upsertDocument({
    String? id,
    required String title,
    String? docType,
    String? docNumber,
    String? issuer,
    String? notes,
    String? folderId,
    int? dueDateMs,
  }) async {
    if (canUpload != null && !canUpload!()) {
      throw const FormatException('edit_forbidden');
    }
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw const FormatException('empty_title');
    }
    final archiveRepo = ArchiveRepository(repo: repo);
    final dueDate = dueDateMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(dueDateMs);
    if (id != null && id.isNotEmpty) {
      final existing = await repo.loadView(id);
      if (existing == null || !_visible(existing)) {
        throw const FormatException('document_not_found');
      }
      if (existing.doc.isLocked == 1) {
        throw const FormatException('legal_hold');
      }
      await repo.updateDocument(
        id,
        DocumentDraft(
          workspaceId: existing.doc.workspaceId,
          folderId: folderId ?? existing.doc.folderId,
          isArchived: existing.isArchived,
          docType: docType ?? existing.doc.docType,
          title: cleanTitle,
          docNumber: docNumber ?? existing.doc.docNumber ?? '',
          issuer: issuer ?? existing.doc.issuer ?? '',
          ownerName: existing.doc.ownerName ?? '',
          category: existing.doc.category ?? '',
          physicalLocation: existing.doc.physicalLocation ?? '',
          notes: notes ?? existing.doc.notes ?? '',
          dueDate: dueDate ?? (existing.doc.dueDate == null ? null : DateTime.fromMillisecondsSinceEpoch(existing.doc.dueDate!)),
        ),
      );
      final updated = await repo.loadView(id);
      return _docSummary(updated!, folderName: null);
    }
    String? wsId;
    if (folderId != null && folderId.isNotEmpty) {
      final f = await archiveRepo.folderById(folderId);
      if (f != null && f.isDeleted == 0) wsId = f.workspaceId;
    }
    final created = await repo.createDocument(
      DocumentDraft(
        workspaceId: wsId,
        folderId: (folderId == null || folderId.isEmpty) ? null : folderId,
        docType: (docType == null || docType.isEmpty) ? 'standard' : docType,
        title: cleanTitle,
        docNumber: (docNumber ?? '').trim(),
        issuer: (issuer ?? '').trim(),
        notes: (notes ?? '').trim(),
        dueDate: dueDate,
      ),
    );
    return _docSummary(created, folderName: null);
  }

  static bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
