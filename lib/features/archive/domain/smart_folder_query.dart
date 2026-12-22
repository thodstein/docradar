import 'dart:convert';
import 'dart:io' show gzip;

import '../../../core/database/app_database.dart';
import '../../../data/models.dart';

/// A node of the archive folder hierarchy with resolved path.
class ArchiveFolderNode {
  const ArchiveFolderNode({
    required this.folder,
    required this.path,
    required this.children,
  });

  final ArchiveFolder folder;
  final String path;
  final List<ArchiveFolderNode> children;

  String get id => folder.id;
  String get name => folder.name;
}

class ArchiveFolderTree {
  ArchiveFolderTree(this.roots, this.pathById);

  final List<ArchiveFolderNode> roots;
  final Map<String, String> pathById;

  String? pathOf(String? id) => id == null ? null : pathById[id];
}

/// Builds a deterministic tree from Drift folder rows. Detached/cyclic rows
/// are ignored on traversal so corrupt input can never cause infinite loops.
class ArchiveFolderTreeBuilder {
  const ArchiveFolderTreeBuilder._();

  static ArchiveFolderTree build(List<ArchiveFolder> folders) {
    final active = folders.where((f) => f.isDeleted == 0).toList()
      ..sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        if (c != 0) return c;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final children = <String?, List<ArchiveFolder>>{};
    for (final f in active) {
      children.putIfAbsent(f.parentId, () => []).add(f);
    }
    final pathById = <String, String>{};
    final visited = <String>{};
    List<ArchiveFolderNode> walk(String? parentId, String prefix) {
      final out = <ArchiveFolderNode>[];
      for (final f in children[parentId] ?? const <ArchiveFolder>[]) {
        if (!visited.add(f.id)) continue;
        final path = prefix.isEmpty ? f.name : '$prefix / ${f.name}';
        pathById[f.id] = path;
        out.add(
          ArchiveFolderNode(folder: f, path: path, children: walk(f.id, path)),
        );
      }
      return out;
    }

    // Only folders whose parent chain reaches null are rendered. A cycle has
    // no root entry, so it is omitted safely without recursion.
    final roots = walk(null, '');
    return ArchiveFolderTree(roots, pathById);
  }
}

/// Smart folder saved filter query (JSON backed).
class SmartFolderQuery {
  const SmartFolderQuery({
    this.text = '',
    this.tags = const [],
    this.category,
    this.docType,
    this.folderId,
    this.archivedOnly = false,
    this.includeArchived = true,
    this.physicalStatus,
    this.onlyWithoutPaper = false,
    this.routingUnconfirmed = false,
    this.pinnedOfflineOnly = false,
    this.retentionDueOnly = false,
    this.hasOriginal,
    this.createdWithinDays,
    this.legalHoldOnly = false,
  });

  final String text;
  final List<String> tags;
  final String? category;
  final String? docType;
  final String? folderId;
  final bool archivedOnly;
  final bool includeArchived;
  final String? physicalStatus;
  final bool onlyWithoutPaper;
  final bool routingUnconfirmed;
  final bool pinnedOfflineOnly;
  final bool retentionDueOnly;
  final bool? hasOriginal;
  final int? createdWithinDays;
  final bool legalHoldOnly;

  Map<String, dynamic> toJson() => {
    if (text.trim().isNotEmpty) 'text': text.trim(),
    if (tags.isNotEmpty) 'tags': tags,
    if (category != null) 'category': category,
    if (docType != null) 'doc_type': docType,
    if (folderId != null) 'folder_id': folderId,
    if (archivedOnly) 'archived_only': true,
    if (!includeArchived) 'include_archived': false,
    if (physicalStatus != null) 'physical_status': physicalStatus,
    if (onlyWithoutPaper) 'only_without_paper': true,
    if (routingUnconfirmed) 'routing_unconfirmed': true,
    if (pinnedOfflineOnly) 'pinned_offline_only': true,
    if (retentionDueOnly) 'retention_due_only': true,
    if (hasOriginal != null) 'has_original': hasOriginal,
    if (createdWithinDays != null) 'created_within_days': createdWithinDays,
    if (legalHoldOnly) 'legal_hold_only': true,
  };

  factory SmartFolderQuery.fromJson(Map<String, dynamic> json) =>
      SmartFolderQuery(
        text: (json['text'] ?? '').toString(),
        tags:
            (json['tags'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
        category: json['category']?.toString(),
        docType: json['doc_type']?.toString(),
        folderId: json['folder_id']?.toString(),
        archivedOnly: json['archived_only'] == true,
        includeArchived: json['include_archived'] != false,
        physicalStatus: json['physical_status']?.toString(),
        onlyWithoutPaper: json['only_without_paper'] == true,
        routingUnconfirmed: json['routing_unconfirmed'] == true,
        pinnedOfflineOnly: json['pinned_offline_only'] == true,
        retentionDueOnly: json['retention_due_only'] == true,
        hasOriginal: json['has_original'] is bool
            ? json['has_original'] as bool
            : null,
        createdWithinDays: (json['created_within_days'] as num?)?.toInt(),
        legalHoldOnly: json['legal_hold_only'] == true,
      );

  factory SmartFolderQuery.decode(String raw) {
    try {
      final m = jsonDecode(raw);
      if (m is Map) return SmartFolderQuery.fromJson(m.cast<String, dynamic>());
    } catch (_) {}
    return const SmartFolderQuery();
  }

  bool matches(DocumentView v, {DateTime? now}) {
    final doc = v.doc;
    final current = now ?? DateTime.now();
    if (!includeArchived && doc.isArchived == 1) return false;
    if (archivedOnly && !v.isArchived) return false;
    if (category != null &&
        category!.isNotEmpty &&
        (doc.category ?? '').toLowerCase() != category!.toLowerCase()) {
      return false;
    }
    if (docType != null && docType!.isNotEmpty && doc.docType != docType) {
      return false;
    }
    if (folderId != null && folderId!.isNotEmpty) {
      if (folderId == '__root__') {
        if ((doc.folderId ?? '').isNotEmpty) return false;
      } else if (doc.folderId != folderId) {
        return false;
      }
    }
    for (final tag in tags) {
      final wanted = tag.replaceAll('#', '').toLowerCase();
      if (!v.tags.any((t) => t.name.toLowerCase() == wanted)) return false;
    }
    if (physicalStatus != null &&
        physicalStatus!.isNotEmpty &&
        doc.physicalStatus != physicalStatus) {
      return false;
    }
    if (onlyWithoutPaper && doc.physicalStatus != 'digital_only') {
      return false;
    }
    if (hasOriginal == true &&
        !const {'on_hand', 'handed_over'}.contains(doc.physicalStatus)) {
      return false;
    }
    if (hasOriginal == false &&
        const {'on_hand', 'handed_over'}.contains(doc.physicalStatus)) {
      return false;
    }
    if (routingUnconfirmed && doc.routingConfirmed != 0) return false;
    if (pinnedOfflineOnly && doc.isPinnedOffline != 1) return false;
    if (legalHoldOnly && doc.isLocked != 1) return false;
    if (retentionDueOnly) {
      final until = doc.retentionUntil;
      if (until == null) return false;
      final dt = DateTime.fromMillisecondsSinceEpoch(until, isUtc: true);
      if (dt.isAfter(current)) return false;
    }
    if (createdWithinDays != null && createdWithinDays! > 0) {
      final cutoff = current.subtract(Duration(days: createdWithinDays!));
      final created = DateTime.fromMillisecondsSinceEpoch(doc.createdAt);
      if (created.isBefore(cutoff)) return false;
    }
    if (text.trim().isNotEmpty) {
      final q = text.trim().toLowerCase();
      final ocrParts = <String>[];
      for (final att in v.attachments) {
        if (att.isDeleted != 0) continue;
        final gz = att.ocrTextGz;
        if (gz == null || gz.isEmpty) continue;
        try {
          ocrParts.add(utf8.decode(gzip.decode(gz), allowMalformed: true));
        } catch (_) {}
      }
      final hay = [
        doc.title,
        doc.docNumber ?? '',
        doc.issuer ?? '',
        doc.ownerName ?? '',
        doc.category ?? '',
        doc.physicalLocation ?? '',
        doc.inventoryCode ?? '',
        doc.notes ?? '',
        v.tags.map((t) => t.name).join(' '),
        ocrParts.join(' '),
      ].join(' ').toLowerCase();
      if (!hay.contains(q)) return false;
    }
    return true;
  }
}

/// Built-in smart folder presets from the TZ.
const List<({String name, String icon, SmartFolderQuery query})>
smartFolderPresets = [
  (
    name: 'Чеки и гарантии за год',
    icon: 'receipt_long',
    query: SmartFolderQuery(
      text: 'чек',
      createdWithinDays: 365,
      includeArchived: true,
    ),
  ),
  (
    name: 'Документы без бумажного оригинала',
    icon: 'cloud_off',
    query: SmartFolderQuery(onlyWithoutPaper: true, includeArchived: true),
  ),
  (
    name: 'Закреплённые офлайн',
    icon: 'offline_pin',
    query: SmartFolderQuery(pinnedOfflineOnly: true, includeArchived: true),
  ),
  (
    name: 'Неподтверждённые автопереносы',
    icon: 'alt_route',
    query: SmartFolderQuery(routingUnconfirmed: true, includeArchived: true),
  ),
  (
    name: 'К утилизации / пересмотру',
    icon: 'delete_sweep',
    query: SmartFolderQuery(retentionDueOnly: true, includeArchived: true),
  ),
];
