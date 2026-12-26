import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../app/app_controller.dart';
import '../../../app/scope.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/dr_date.dart';
import '../../../data/models.dart';
import '../../../ui/widgets/common.dart';
import '../../../ui/widgets/new_document_dialog.dart';
import 'dry_run_sort_dialog.dart';
import 'semantic_grouping_dialog.dart';
import 'archive_shell_screen.dart' show SnippetHighlight;
import '../domain/smart_folder_query.dart';
import 'on_demand_pdf_viewer.dart';
import 'widgets/folder_tree_widget.dart';
import 'widgets/pc_connection_badge.dart';

/// Android / narrow client: folder navigation, instant FTS5 search, preview
/// cache status (На ПК / Офлайн / Закреплён), offline pin and on-demand viewer.
class ArchiveMobileScreen extends StatefulWidget {
  const ArchiveMobileScreen({
    super.key,
    this.initialFolderId,
    this.initialQuery,
  });

  final String? initialFolderId;
  final String? initialQuery;

  @override
  State<ArchiveMobileScreen> createState() => _ArchiveMobileScreenState();
}

class _ArchiveMobileScreenState extends State<ArchiveMobileScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String? _folderId;
  String? _workspaceId;
  String? _selectedSmartFolderId;
  String _scope = 'folder'; // folder | archive | all
  Map<String, FtsSnippetHit> _snippets = const {};
  int _generation = 0;
  bool _onlyWithoutPaper = false;
  bool _onlyRetentionDue = false;
  bool _onlyPinned = false;

  @override
  void initState() {
    super.initState();
    _folderId = widget.initialFolderId;
    final q = widget.initialQuery?.trim() ?? '';
    if (q.isNotEmpty) {
      _searchCtrl.text = q;
      WidgetsBinding.instance.addPostFrameCallback((_) => _runFts(q));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _runFts(value.trim());
    });
    setState(() {});
  }

  Future<void> _runFts(String q) async {
    final gen = ++_generation;
    if (q.isEmpty) {
      if (mounted) setState(() => _snippets = const {});
      return;
    }
    final hits = await AppScope.read(context).searchSnippets(q);
    if (!mounted || gen != _generation) return;
    setState(() => _snippets = {for (final h in hits) h.documentId: h});
  }

  Set<String> _descendants(AppController controller, String? id) {
    if (id == null) return const {};
    final out = {id};
    var changed = true;
    while (changed) {
      changed = false;
      for (final f in controller.archiveFolders) {
        if (f.parentId != null && out.contains(f.parentId) && out.add(f.id)) {
          changed = true;
        }
      }
    }
    return out;
  }

  String? _effectiveWorkspace(AppController controller) {
    if (_workspaceId != null &&
        controller.visibleWorkspaces.any((w) => w.id == _workspaceId)) {
      return _workspaceId;
    }
    for (final f in controller.archiveFolders) {
      if (f.id == _folderId) return f.workspaceId;
    }
    return controller.visibleWorkspaces.firstOrNull?.id;
  }

  List<DocumentView> _docs(AppController controller) {
    final query = _searchCtrl.text.trim().toLowerCase();
    final tokens = query
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final folderSet = _descendants(controller, _folderId);
    final effectiveWorkspace = _effectiveWorkspace(controller);
    SmartFolderQuery? activeSmartQuery;
    if (_selectedSmartFolderId != null) {
      final sf = controller.smartFolders
          .where((s) => s.id == _selectedSmartFolderId && s.isDeleted == 0)
          .firstOrNull;
      if (sf != null) {
        activeSmartQuery = SmartFolderQuery.decode(sf.filterQueryJson);
      }
    }
    final out = <DocumentView>[];
    for (final v in controller.visibleViews) {
      if (v.doc.isDeleted != 0) continue;
      if (effectiveWorkspace != null &&
          v.doc.workspaceId != effectiveWorkspace) {
        continue;
      }
      if (activeSmartQuery != null && !activeSmartQuery.matches(v)) continue;
      if (_scope == 'archive' && !v.isArchived) continue;
      if (_scope == 'folder' &&
          _folderId != null &&
          !folderSet.contains(v.doc.folderId)) {
        continue;
      }
      if (_onlyWithoutPaper && v.doc.physicalStatus != 'digital_only') {
        continue;
      }
      if (_onlyRetentionDue && !v.isRetentionDue) continue;
      if (_onlyPinned && v.doc.isPinnedOffline != 1) continue;
      if (tokens.isNotEmpty) {
        final hay = [
          v.title,
          v.doc.docNumber ?? '',
          v.doc.issuer ?? '',
          v.doc.ownerName ?? '',
          v.doc.inventoryCode ?? '',
          v.doc.physicalLocation ?? '',
          ...v.tags.map((t) => t.name),
        ].join(' ').toLowerCase();
        final local = tokens.every(hay.contains);
        if (!local && !_snippets.containsKey(v.id)) continue;
      }
      out.add(v);
    }
    out.sort((a, b) {
      final da = a.doc.issueDate ?? a.doc.createdAt;
      final db = b.doc.issueDate ?? b.doc.createdAt;
      return db.compareTo(da);
    });
    return out;
  }

  Future<void> _scanBarcodeForSearch() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final raw = await showDialog<String>(
      context: context,
      builder: (_) => const _MobileSearchBarcodeDialog(),
    );
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    _searchCtrl.text = raw.trim();
    _onSearchChanged(raw.trim());
  }

  Future<void> _showMoveFolderSheet(
    AppController controller,
    ArchiveFolder folder,
  ) async {
    final excluded = _descendants(controller, folder.id);
    final candidates = controller.archiveFolders
        .where(
          (f) =>
              f.isDeleted == 0 &&
              f.workspaceId == folder.workspaceId &&
              !excluded.contains(f.id),
        )
        .toList();
    final target = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text(
                'Переместить папку «${folder.name}»',
                style: Theme.of(
                  ctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: const Text('В корень архива'),
              onTap: () => Navigator.pop(ctx, '__root__'),
            ),
            for (final c in candidates)
              ListTile(
                leading: Icon(
                  archiveIconFor(c.icon),
                  color: archiveColorFromHex(c.colorHex),
                ),
                title: Text(controller.archiveFolderPath(c.id) ?? c.name),
                onTap: () => Navigator.pop(ctx, c.id),
              ),
          ],
        ),
      ),
    );
    if (target == null || !mounted) return;
    final parentId = target == '__root__' ? null : target;
    await controller.archiveRepo.updateFolder(
      folder.id,
      parentId: parentId,
      clearParent: parentId == null,
    );
    await controller.refresh();
    if (mounted) {
      showSnack(context, 'Папка «${folder.name}» перемещена.');
    }
  }

  Future<void> _showMoveDocumentSheet(
    AppController controller,
    DocumentView view,
  ) async {
    final candidates = controller.archiveFolders
        .where(
          (f) => f.isDeleted == 0 && f.workspaceId == view.doc.workspaceId,
        )
        .toList();
    final target = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text(
                'Переместить «${view.title}»',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  ctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.folder_off_outlined),
              title: const Text('Без папки (корень)'),
              selected: view.doc.folderId == null,
              onTap: () => Navigator.pop(ctx, '__root__'),
            ),
            for (final c in candidates)
              ListTile(
                leading: Icon(
                  archiveIconFor(c.icon),
                  color: archiveColorFromHex(c.colorHex),
                ),
                title: Text(controller.archiveFolderPath(c.id) ?? c.name),
                selected: view.doc.folderId == c.id,
                onTap: () => Navigator.pop(ctx, c.id),
              ),
          ],
        ),
      ),
    );
    if (target == null || !mounted) return;
    await controller.moveDocumentToFolder(
      view.id,
      target == '__root__' ? null : target,
    );
    if (mounted) {
      showSnack(context, 'Документ перемещён.');
    }
  }

  Future<void> _openViewer(Attachment att) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OnDemandPdfViewerScreen(attachmentId: att.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final docs = _docs(controller);
    final effectiveWorkspace = _effectiveWorkspace(controller);
    final childFolders = controller.archiveFolders
        .where(
          (f) =>
              f.isDeleted == 0 &&
              (effectiveWorkspace == null ||
                  f.workspaceId == effectiveWorkspace) &&
              (_folderId == null
                  ? f.parentId == null
                  : f.parentId == _folderId),
        )
        .toList();
    final folderPath = controller.archiveFolderPath(_folderId);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Архив',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const PcConnectionBadge(compact: true),
                  IconButton(
                    tooltip: 'Правила автосортировки',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => context.go('/archive/routing'),
                    icon: const Icon(Icons.rule_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Новый документ в Архив',
                    visualDensity: VisualDensity.compact,
                    onPressed: () async {
                      final controller = AppScope.read(context);
                      final view = await showNewDocumentDialog(
                        context,
                        initialFolderId: _folderId,
                        initialArchived: true,
                        initialWorkspaceId: effectiveWorkspace,
                      );
                      if (view != null) {
                        await controller.refresh();
                      }
                    },
                    icon: const Icon(Icons.note_add_outlined, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Автосортировка (Dry Run)',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => showDryRunSortDialog(context),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Группировка по смыслу',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => showSemanticGroupingDialog(context),
                    icon: const Icon(Icons.hub_outlined, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Режим показа',
                    visualDensity: VisualDensity.compact,
                    onPressed: _folderId == null
                        ? null
                        : () => controller.enterInspectionForFolder(_folderId!),
                    icon: const Icon(Icons.visibility_outlined, size: 20),
                  ),
                ],
              ),
              if (controller.visibleWorkspaces.length > 1) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final w in controller.visibleWorkspaces)
                      ChoiceChip(
                        label: Text(w.name),
                        selected: effectiveWorkspace == w.id,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() {
                          _workspaceId = w.id;
                          _folderId = null;
                        }),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                key: const Key('archive-mobile-search'),
                controller: _searchCtrl,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Поиск по архиву, штрихкоду и OCR…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!kIsWeb && Platform.isAndroid)
                        IconButton(
                          tooltip: 'Сканировать инвентарный код',
                          onPressed: _scanBarcodeForSearch,
                          icon: const Icon(
                            Icons.qr_code_scanner_rounded,
                            size: 19,
                          ),
                        ),
                      if (_searchCtrl.text.isNotEmpty)
                        IconButton(
                          tooltip: 'Очистить',
                          onPressed: () {
                            _searchCtrl.clear();
                            _onSearchChanged('');
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  ChoiceChip(
                    key: const Key('mobile-scope-folder'),
                    label: const Text('Папка'),
                    selected: _scope == 'folder',
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _scope = 'folder'),
                  ),
                  ChoiceChip(
                    key: const Key('mobile-scope-archive'),
                    label: const Text('Весь архив'),
                    selected: _scope == 'archive',
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _scope = 'archive'),
                  ),
                  ChoiceChip(
                    key: const Key('mobile-scope-all'),
                    label: const Text('Радар + Архив'),
                    selected: _scope == 'all',
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _scope = 'all'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (controller.smartFolders.any((s) => s.isDeleted == 0)) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final sf in controller.smartFolders.where(
                        (s) => s.isDeleted == 0,
                      ))
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            key: Key('mobile-smart-folder-${sf.id}'),
                            avatar: const Icon(
                              Icons.auto_awesome_outlined,
                              size: 15,
                            ),
                            label: Text(
                              '${sf.name} · ${controller.visibleViews.where((v) => v.doc.isDeleted == 0 && (effectiveWorkspace == null || v.doc.workspaceId == effectiveWorkspace) && SmartFolderQuery.decode(sf.filterQueryJson).matches(v)).length}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: _selectedSmartFolderId == sf.id,
                            visualDensity: VisualDensity.compact,
                            onSelected: (selected) => setState(() {
                              _selectedSmartFolderId = selected ? sf.id : null;
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
              ],
              Row(
                children: [
                  if (_folderId != null)
                    IconButton(
                      tooltip: 'На уровень выше',
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        final current = controller.archiveFolders
                            .where((f) => f.id == _folderId)
                            .firstOrNull;
                        setState(() => _folderId = current?.parentId);
                      },
                      icon: const Icon(Icons.arrow_back_rounded, size: 19),
                    ),
                  Expanded(
                    child: Text(
                      folderPath ?? 'Все папки',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${docs.length}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (childFolders.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (_folderId != null)
                      ActionChip(
                        avatar: const Icon(Icons.all_inbox_rounded, size: 15),
                        label: const Text('Все'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() => _folderId = null),
                      ),
                    for (final f in childFolders)
                      GestureDetector(
                        onLongPress: () => _showMoveFolderSheet(controller, f),
                        child: ActionChip(
                          avatar: Icon(
                            archiveIconFor(f.icon),
                            size: 15,
                            color: archiveColorFromHex(f.colorHex),
                          ),
                          label: Text(
                            f.name,
                            style: const TextStyle(fontSize: 12),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _folderId = f.id),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  FilterChip(
                    label: const Text('Без бумаги'),
                    selected: _onlyWithoutPaper,
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setState(() => _onlyWithoutPaper = v),
                  ),
                  FilterChip(
                    label: const Text('Закреплённые'),
                    selected: _onlyPinned,
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setState(() => _onlyPinned = v),
                  ),
                  FilterChip(
                    label: const Text('К утилизации'),
                    selected: _onlyRetentionDue,
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => setState(() => _onlyRetentionDue = v),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (docs.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'Документов не найдено. Измените запрос или папку.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                for (final v in docs) _mobileDocCard(context, controller, v),
            ],
          ),
        ),
      ],
    );
  }

  Widget _mobileDocCard(
    BuildContext context,
    AppController controller,
    DocumentView view,
  ) {
    final theme = Theme.of(context);
    final primary = view.attachments.where((a) => a.isDeleted == 0).firstOrNull;
    final snippet = _snippets[view.id]?.snippet;
    final cached =
        primary != null &&
        primary.isCachedLocally == 1 &&
        controller.repo.blobs.exists(primary.blobUuid);
    final folder = controller.archiveFolderPath(view.doc.folderId);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.go('/doc/${view.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      view.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  StatusPill(status: view.status, compact: true),
                  PopupMenuButton<String>(
                    tooltip: 'Действия',
                    padding: EdgeInsets.zero,
                    onSelected: (action) async {
                      switch (action) {
                        case 'archive':
                          await controller.archiveDocumentToFolder(
                            view.id,
                            folderId: view.doc.folderId,
                          );
                        case 'unarchive':
                          await controller.unarchiveDocument(view.id);
                        case 'pin':
                          await controller.setDocumentPinnedOffline(
                            view.id,
                            view.doc.isPinnedOffline != 1,
                          );
                        case 'tray':
                          controller.toggleBundleTray(view.id);
                        case 'folder':
                          await _showMoveDocumentSheet(controller, view);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: view.isArchived ? 'unarchive' : 'archive',
                        child: Text(
                          view.isArchived ? 'Разархивировать' : 'В архив',
                        ),
                      ),
                      PopupMenuItem(
                        value: 'pin',
                        child: Text(
                          view.doc.isPinnedOffline == 1
                              ? 'Открепить офлайн'
                              : 'Закрепить офлайн',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'folder',
                        child: Text('Переместить в папку…'),
                      ),
                      const PopupMenuItem(
                        value: 'tray',
                        child: Text('В сборку пакета'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  if (folder != null) ...[
                    Icon(
                      Icons.folder_outlined,
                      size: 13,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        folder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    formatDate(
                      msToDate(view.doc.issueDate) ??
                          msToDate(view.doc.createdAt) ??
                          DateTime.now(),
                    ),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (snippet != null && snippet.isNotEmpty) ...[
                const SizedBox(height: 4),
                SnippetHighlight(snippet: snippet, maxLines: 2),
              ],
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (primary != null)
                    Chip(
                      avatar: Icon(
                        cached
                            ? Icons.offline_pin_rounded
                            : Icons.cloud_outlined,
                        size: 14,
                        color: cached
                            ? const Color(0xFF15803D)
                            : theme.colorScheme.primary,
                      ),
                      label: Text(
                        cached ? 'Офлайн' : 'На ПК',
                        style: theme.textTheme.labelSmall,
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                  if (view.doc.isPinnedOffline == 1)
                    const Chip(
                      avatar: Icon(Icons.push_pin_rounded, size: 14),
                      label: Text('Закреплён'),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                  if (view.doc.isLocked == 1)
                    const Chip(
                      avatar: Icon(Icons.lock_rounded, size: 14),
                      label: Text('Legal Hold'),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                  if (view.doc.routingConfirmed == 0)
                    const Chip(
                      avatar: Icon(Icons.auto_awesome_rounded, size: 14),
                      label: Text('Авто'),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                  if ((view.doc.inventoryCode ?? '').isNotEmpty)
                    Text(
                      view.doc.inventoryCode!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  if (primary != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: () => _openViewer(primary),
                      icon: const Icon(Icons.visibility_outlined, size: 16),
                      label: const Text('Просмотр'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileSearchBarcodeDialog extends StatefulWidget {
  const _MobileSearchBarcodeDialog();

  @override
  State<_MobileSearchBarcodeDialog> createState() =>
      _MobileSearchBarcodeDialogState();
}

class _MobileSearchBarcodeDialogState
    extends State<_MobileSearchBarcodeDialog> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [
      BarcodeFormat.qrCode,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.code93,
      BarcodeFormat.ean13,
      BarcodeFormat.dataMatrix,
    ],
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Поиск по штрихкоду'),
      content: SizedBox(
        width: 320,
        height: 320,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              if (_handled) return;
              for (final barcode in capture.barcodes) {
                final raw = barcode.rawValue;
                if (raw != null && raw.trim().isNotEmpty) {
                  _handled = true;
                  Navigator.pop(context, raw);
                  return;
                }
              }
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
      ],
    );
  }
}
