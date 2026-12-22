import 'package:flutter/material.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/smart_folder_query.dart';

Color? archiveColorFromHex(String? hex) {
  if (hex == null) return null;
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length != 6) return null;
  final value = int.tryParse(clean, radix: 16);
  return value == null ? null : Color(0xFF000000 | value);
}

IconData archiveIconFor(String? name) => switch (name) {
  'local_fire_department' => Icons.local_fire_department_outlined,
  'sensors' => Icons.sensors_rounded,
  'school' => Icons.school_outlined,
  'description' => Icons.description_outlined,
  'build' => Icons.build_outlined,
  'security' => Icons.security_rounded,
  'gavel' => Icons.gavel_rounded,
  'verified_user' => Icons.verified_user_outlined,
  'scanner' => Icons.document_scanner_outlined,
  'mail' => Icons.mail_outline_rounded,
  'groups' => Icons.groups_outlined,
  'health_and_safety' => Icons.health_and_safety_outlined,
  'crisis_alert' => Icons.crisis_alert_outlined,
  'handshake' => Icons.handshake_outlined,
  'directions_car' => Icons.directions_car_outlined,
  'home_work' => Icons.home_work_outlined,
  'medical_services' => Icons.medical_services_outlined,
  'inventory_2' => Icons.inventory_2_outlined,
  _ => Icons.folder_outlined,
};

/// Hierarchical archive folder tree with document/folder drag & drop
/// (Windows desktop) and tap selection. Counts show descendant totals.
class FolderTreeWidget extends StatefulWidget {
  const FolderTreeWidget({
    super.key,
    required this.folders,
    required this.selectedId,
    required this.onSelected,
    this.workspaceId,
    this.counts = const {},
    this.onDocumentDropped,
    this.onFolderDropped,
    this.showRoot = true,
    this.dense = true,
  });

  final List<ArchiveFolder> folders;
  final String? selectedId;
  final ValueChanged<String?> onSelected;
  final String? workspaceId;
  final Map<String, int> counts;
  final void Function(String documentId, String? folderId)? onDocumentDropped;
  final void Function(String folderId, String? newParentId)? onFolderDropped;
  final bool showRoot;
  final bool dense;

  @override
  State<FolderTreeWidget> createState() => _FolderTreeWidgetState();
}

class _FolderTreeWidgetState extends State<FolderTreeWidget> {
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    for (final f in widget.folders) {
      if (f.parentId == null) _expanded.add(f.id);
    }
  }

  @override
  void didUpdateWidget(covariant FolderTreeWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final tree = ArchiveFolderTreeBuilder.build(widget.folders);
    final path = widget.selectedId == null
        ? null
        : tree.pathById[widget.selectedId];
    if (path == null) return;
    final byName = {
      for (final f in widget.folders)
        if (f.isDeleted == 0) '${f.parentId ?? ''}|${f.name}': f,
    };
    final parts = path.split(' / ');
    String? parent;
    for (final part in parts) {
      final node = byName['${parent ?? ''}|$part'];
      if (node == null) break;
      _expanded.add(node.id);
      parent = node.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final folders = widget.folders
        .where(
          (f) =>
              f.isDeleted == 0 &&
              (widget.workspaceId == null ||
                  f.workspaceId == widget.workspaceId),
        )
        .toList();
    final tree = ArchiveFolderTreeBuilder.build(folders);
    final children = <String?, List<ArchiveFolderNode>>{};
    void indexNodes(List<ArchiveFolderNode> nodes) {
      for (final n in nodes) {
        children.putIfAbsent(n.folder.parentId, () => []).add(n);
        indexNodes(n.children);
      }
    }

    indexNodes(tree.roots);

    List<Widget> buildLevel(String? parentId, int depth) {
      final nodes = children[parentId] ?? const <ArchiveFolderNode>[];
      final out = <Widget>[];
      for (final node in nodes) {
        final f = node.folder;
        final hasChildren = (children[f.id] ?? const []).isNotEmpty;
        final expanded = _expanded.contains(f.id);
        final selected = widget.selectedId == f.id;
        final color = archiveColorFromHex(f.colorHex);
        final count = widget.counts[f.id] ?? 0;
        Widget tile = ListTile(
          dense: widget.dense,
          contentPadding: EdgeInsets.only(left: 8.0 + depth * 14, right: 8),
          visualDensity: widget.dense ? VisualDensity.compact : null,
          selected: selected,
          selectedTileColor: theme.colorScheme.primaryContainer.withValues(
            alpha: 0.55,
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          leading: SizedBox(
            width: 24,
            child: hasChildren
                ? InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => setState(() {
                      if (expanded) {
                        _expanded.remove(f.id);
                      } else {
                        _expanded.add(f.id);
                      }
                    }),
                    child: Icon(
                      expanded
                          ? Icons.expand_more_rounded
                          : Icons.chevron_right_rounded,
                      size: 18,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          title: Row(
            children: [
              Icon(
                archiveIconFor(f.icon),
                size: 17,
                color: color ?? theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  f.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              if (count > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    style: theme.textTheme.labelSmall?.copyWith(fontSize: 10.5),
                  ),
                ),
              if (f.isPinnedOffline == 1)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(
                    Icons.push_pin_rounded,
                    size: 13,
                    color: theme.colorScheme.primary,
                  ),
                ),
            ],
          ),
          onTap: () => widget.onSelected(f.id),
        );
        final rowTile = tile;
        tile = DragTarget<Object>(
          onWillAcceptWithDetails: (details) {
            final data = details.data;
            if (data is DocumentViewLike) return true;
            if (data is ArchiveFolder) return data.id != f.id;
            return false;
          },
          onAcceptWithDetails: (details) {
            final data = details.data;
            if (data is DocumentViewLike) {
              widget.onDocumentDropped?.call(data.documentId, f.id);
            } else if (data is ArchiveFolder) {
              widget.onFolderDropped?.call(data.id, f.id);
            }
          },
          builder: (context, candidates, rejected) {
            final hover = candidates.isNotEmpty;
            return Container(
              decoration: hover
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: theme.colorScheme.primary),
                    )
                  : null,
              child: Draggable<ArchiveFolder>(
                data: f,
                feedback: Material(
                  elevation: 4,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Text(f.name),
                  ),
                ),
                childWhenDragging: Opacity(opacity: 0.4, child: rowTile),
                child: rowTile,
              ),
            );
          },
        );
        out.add(tile);
        if (expanded && hasChildren) {
          out.addAll(buildLevel(f.id, depth + 1));
        }
      }
      return out;
    }

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
      children: [
        if (widget.showRoot)
          DragTarget<Object>(
            onWillAcceptWithDetails: (d) =>
                (d.data is DocumentViewLike &&
                    widget.onDocumentDropped != null) ||
                (d.data is ArchiveFolder && widget.onFolderDropped != null),
            onAcceptWithDetails: (d) {
              final data = d.data;
              if (data is DocumentViewLike) {
                widget.onDocumentDropped?.call(data.documentId, null);
              } else if (data is ArchiveFolder) {
                widget.onFolderDropped?.call(data.id, null);
              }
            },
            builder: (context, candidates, rejected) => ListTile(
              dense: widget.dense,
              selected: widget.selectedId == null,
              visualDensity: widget.dense ? VisualDensity.compact : null,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              leading: const Icon(Icons.all_inbox_rounded, size: 18),
              title: const Text('Все папки'),
              trailing: Text(
                '${widget.counts['__all__'] ?? widget.counts.values.fold<int>(0, (s, v) => s + v)}',
                style: theme.textTheme.labelSmall,
              ),
              onTap: () => widget.onSelected(null),
            ),
          ),
        ...buildLevel(null, 0),
        if (folders.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Папок пока нет. Создайте первую папку или подключите пресеты категорий.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// Minimal interface so folder tree accepts document drag payloads without
/// importing widgets/models into core helpers. DocumentViewLike adapter can
/// be implemented via `ArchiveDocumentDragData`.
abstract class DocumentViewLike {
  String get documentId;
}

class ArchiveDocumentDragData implements DocumentViewLike {
  const ArchiveDocumentDragData({
    required this.documentId,
    required this.title,
  });
  @override
  final String documentId;
  final String title;
}

/// Bottom-sheet/dialog folder picker used by move actions.
Future<String?> showArchiveFolderPicker(
  BuildContext context,
  List<ArchiveFolder> folders, {
  String? selectedId,
  String title = 'Выберите папку',
  String? workspaceId,
}) {
  final tree = ArchiveFolderTreeBuilder.build(
    folders
        .where(
          (f) =>
              f.isDeleted == 0 &&
              (workspaceId == null || f.workspaceId == workspaceId),
        )
        .toList(),
  );
  final pathById = tree.pathById;
  final sorted = [...pathById.entries]
    ..sort((a, b) => a.value.compareTo(b.value));
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        height: 380,
        child: sorted.isEmpty
            ? const Center(child: Text('Нет доступных папок.'))
            : ListView.builder(
                itemCount: sorted.length,
                itemBuilder: (_, i) {
                  final e = sorted[i];
                  final f = folders.firstWhere((x) => x.id == e.key);
                  return ListTile(
                    dense: true,
                    selected: e.key == selectedId,
                    leading: Icon(
                      archiveIconFor(f.icon),
                      size: 18,
                      color: archiveColorFromHex(f.colorHex),
                    ),
                    title: Text(
                      e.value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.pop(ctx, e.key),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Отмена'),
        ),
        if (selectedId != null)
          TextButton(
            onPressed: () => Navigator.pop(ctx, '__root__'),
            child: const Text('Без папки'),
          ),
      ],
    ),
  ).then((v) => v);
}
