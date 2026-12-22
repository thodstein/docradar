import '../../../core/database/app_database.dart';

/// UI-ready archive folder model derived from Drift [ArchiveFolder].
class ArchiveFolderModel {
  const ArchiveFolderModel({
    required this.id,
    required this.workspaceId,
    required this.name,
    this.parentId,
    this.description,
    this.icon,
    this.colorHex,
    this.isPinnedOffline = false,
    this.sortOrder = 0,
    this.path = '',
    this.documentCount = 0,
  });

  final String id;
  final String workspaceId;
  final String? parentId;
  final String name;
  final String? description;
  final String? icon;
  final String? colorHex;
  final bool isPinnedOffline;
  final int sortOrder;
  final String path;
  final int documentCount;

  factory ArchiveFolderModel.fromRow(
    ArchiveFolder row, {
    String path = '',
    int documentCount = 0,
  }) => ArchiveFolderModel(
    id: row.id,
    workspaceId: row.workspaceId,
    parentId: row.parentId,
    name: row.name,
    description: row.description,
    icon: row.icon,
    colorHex: row.colorHex,
    isPinnedOffline: row.isPinnedOffline == 1,
    sortOrder: row.sortOrder,
    path: path,
    documentCount: documentCount,
  );

  ArchiveFolderModel copyWith({String? path, int? documentCount}) =>
      ArchiveFolderModel(
        id: id,
        workspaceId: workspaceId,
        parentId: parentId,
        name: name,
        description: description,
        icon: icon,
        colorHex: colorHex,
        isPinnedOffline: isPinnedOffline,
        sortOrder: sortOrder,
        path: path ?? this.path,
        documentCount: documentCount ?? this.documentCount,
      );
}
