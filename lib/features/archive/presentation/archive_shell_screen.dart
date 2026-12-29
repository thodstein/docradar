import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_controller.dart';
import '../../../app/scope.dart';
import '../../../core/ai/ai_privacy_gate.dart';
import '../../../core/archive/asn_service.dart';
import '../../../core/archive/on_demand/page_preview_service.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/dr_date.dart';
import '../../../data/models.dart';
import '../../../ui/widgets/ai_vault_qa_dialog.dart';
import '../../../ui/widgets/common.dart';
import '../../../ui/widgets/new_document_dialog.dart';
import '../../../ui/widgets/pickers.dart';
import '../domain/smart_folder_query.dart';
import 'archive_mobile_screen.dart';
import 'dry_run_sort_dialog.dart';
import 'folder_sets_dialog.dart';
import 'on_demand_pdf_viewer.dart';
import 'routing_rules_screen.dart' show showImportPresetsDialog;
import 'semantic_grouping_dialog.dart';
import 'widgets/bulk_import_dialog.dart';
import 'widgets/folder_tree_widget.dart';
import 'widgets/pc_connection_badge.dart';

class ArchiveShellScreen extends StatefulWidget {
  const ArchiveShellScreen({
    super.key,
    this.initialFolderId,
    this.initialQuery,
  });

  final String? initialFolderId;
  final String? initialQuery;

  @override
  State<ArchiveShellScreen> createState() => _ArchiveShellScreenState();
}

class _ArchiveShellScreenState extends State<ArchiveShellScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String _scope = 'folder'; // folder | archive | all
  String _mode = 'table'; // table | grid | timeline
  String? _selectedFolderId;
  String? _selectedDocId;
  String? _workspaceId;
  SmartFolderQuery? _smartFilter;
  String? _smartName;
  Map<String, FtsSnippetHit> _snippets = const {};
  int _ftsGeneration = 0;

  @override
  void initState() {
    super.initState();
    _selectedFolderId = widget.initialFolderId;
    if (widget.initialQuery != null && widget.initialQuery!.trim().isNotEmpty) {
      _searchCtrl.text = widget.initialQuery!.trim();
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _runFts(widget.initialQuery!.trim()),
      );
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
    _debounce = Timer(const Duration(milliseconds: 220), () {
      _runFts(value.trim());
    });
    setState(() {});
  }

  Future<void> _runFts(String query) async {
    final gen = ++_ftsGeneration;
    if (query.isEmpty) {
      if (mounted) setState(() => _snippets = const {});
      return;
    }
    final controller = AppScope.read(context);
    final hits = await controller.searchSnippets(query);
    if (!mounted || gen != _ftsGeneration) return;
    setState(() {
      _snippets = {for (final h in hits) h.documentId: h};
    });
  }

  Set<String> _folderWithDescendants(AppController controller, String? id) {
    if (id == null) return const {};
    final out = <String>{id};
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
      if (f.id == _selectedFolderId) return f.workspaceId;
    }
    return controller.visibleWorkspaces.firstOrNull?.id;
  }

  List<DocumentView> _filterDocs(AppController controller) {
    final query = _searchCtrl.text.trim().toLowerCase();
    final tokens = query
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final folderSet = _scope == 'folder'
        ? _folderWithDescendants(controller, _selectedFolderId)
        : const <String>{};
    final effectiveWorkspace = _effectiveWorkspace(controller);
    final out = <DocumentView>[];
    for (final v in controller.visibleViews) {
      if (v.doc.isDeleted != 0) continue;
      if (effectiveWorkspace != null &&
          v.doc.workspaceId != effectiveWorkspace) {
        continue;
      }
      if (_smartFilter != null && !_smartFilter!.matches(v)) continue;
      if (_smartFilter == null) {
        if (_scope == 'archive' && !v.isArchived) continue;
        if (_scope == 'folder' &&
            _selectedFolderId != null &&
            !folderSet.contains(v.doc.folderId)) {
          continue;
        }
      }
      if (tokens.isNotEmpty) {
        final hay = [
          v.title,
          v.doc.docNumber ?? '',
          v.doc.issuer ?? '',
          v.doc.ownerName ?? '',
          v.doc.category ?? '',
          v.doc.inventoryCode ?? '',
          if (v.doc.asnNumber != null) AsnService.formatAsn(v.doc.asnNumber!),
          v.doc.physicalLocation ?? '',
          ...v.tags.map((t) => t.name),
        ].join(' ').toLowerCase();
        final localMatch = tokens.every(hay.contains);
        if (!localMatch && !_snippets.containsKey(v.id)) continue;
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

  Future<String?> _resolveSelectedFolderWorkspace(
    AppController controller,
  ) async {
    final id = _selectedFolderId;
    if (id == null) return null;
    final folder = await controller.archiveRepo.folderById(id);
    return folder?.workspaceId;
  }

  Future<void> _createFolder(AppController controller) async {
    final nameCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая папка архива'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Название папки *',
            helperText: _selectedFolderId == null
                ? 'Корневой уровень'
                : 'Внутри: ${controller.archiveFolderPath(_selectedFolderId) ?? ''}',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, nameCtrl.text.trim()),
            child: const Text('Создать'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (name == null || name.isEmpty) return;
    try {
      final folder = await controller.archiveRepo.createFolder(
        name: name,
        parentId: _selectedFolderId,
        workspaceId:
            _workspaceId ??
            (await _resolveSelectedFolderWorkspace(controller)) ??
            controller.visibleWorkspaces.firstOrNull?.id ??
            await controller.archiveRepo.defaultWorkspaceId(),
      );
      await controller.refresh();
      if (mounted) setState(() => _selectedFolderId = folder.id);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Future<void> _deleteFolder(AppController controller, String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить папку?'),
        content: const Text(
          'Документы будут перемещены в родительскую папку. Вложенные папки удаляются рекурсивно.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await controller.archiveRepo.deleteFolder(id, recursive: true);
      await controller.refresh();
      if (mounted) setState(() => _selectedFolderId = null);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Future<void> _moveDoc(
    AppController controller,
    String docId,
    String? folderId,
  ) async {
    try {
      await controller.moveDocumentToFolder(docId, folderId);
      if (mounted) {
        showSnack(
          context,
          folderId == null
              ? 'Документ перемещён в корень архива.'
              : 'Документ перемещён: ${controller.archiveFolderPath(folderId) ?? ''}',
        );
      }
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Future<void> _toggleFolderPin(AppController controller, String id) async {
    final folder = await controller.archiveRepo.folderById(id);
    if (folder == null) return;
    final next = folder.isPinnedOffline != 1;
    try {
      await controller.setFolderPinnedOffline(id, next);
      if (mounted) {
        showSnack(
          context,
          next
              ? 'Папка закреплена офлайн: оригиналы документов будут храниться на устройстве.'
              : 'Закрепление папки офлайн снято.',
        );
      }
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Future<void> _editFolderProperties(
    AppController controller,
    String id,
  ) async {
    final folder = await controller.archiveRepo.folderById(id);
    if (folder == null) return;
    final result =
        await showDialog<
          ({String name, String description, String icon, String colorHex})
        >(
          context: context,
          builder: (_) => _FolderPropertiesDialog(folder: folder),
        );
    if (result == null) return;
    try {
      await controller.archiveRepo.updateFolder(
        id,
        name: result.name,
        description: result.description,
        icon: result.icon,
        colorHex: result.colorHex,
      );
      await controller.refresh();
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Future<void> _createArchiveDocument(AppController controller) async {
    final effectiveWorkspaceId = _effectiveWorkspace(controller);
    final view = await showNewDocumentDialog(
      context,
      initialFolderId: _selectedFolderId,
      initialArchived: true,
      initialWorkspaceId: effectiveWorkspaceId,
    );
    if (view != null && mounted) {
      await controller.refresh();
      if (mounted) context.go('/doc/${view.id}');
    }
  }

  Future<void> _buildSmartFolder(AppController controller) async {
    final result = await showDialog<({String name, SmartFolderQuery query})>(
      context: context,
      builder: (_) => _SmartFolderBuilderDialog(
        initialName: _searchCtrl.text.trim(),
        initialQuery: SmartFolderQuery(
          text: _searchCtrl.text.trim(),
          archivedOnly: _scope == 'archive',
          folderId: _scope == 'folder' ? _selectedFolderId : null,
        ),
      ),
    );
    if (result == null) return;
    try {
      await controller.archiveRepo.saveSmartFolder(
        name: result.name,
        query: result.query,
        workspaceId:
            _workspaceId ??
            (await _resolveSelectedFolderWorkspace(controller)) ??
            controller.visibleWorkspaces.firstOrNull?.id ??
            await controller.archiveRepo.defaultWorkspaceId(),
      );
      await controller.refresh();
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 820) {
          return ArchiveMobileScreen(
            initialFolderId: widget.initialFolderId,
            initialQuery: widget.initialQuery,
          );
        }
        return _buildDesktop(context);
      },
    );
  }

  Widget _buildDesktop(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final docs = _filterDocs(controller);
    final effectiveWorkspaceId = _effectiveWorkspace(controller);
    DocumentView? selected;
    if (_selectedDocId != null) {
      for (final v in controller.visibleViews) {
        if (v.id == _selectedDocId &&
            (effectiveWorkspaceId == null ||
                v.doc.workspaceId == effectiveWorkspaceId)) {
          selected = v;
          break;
        }
      }
    }
    final folders = controller.archiveFolders
        .where(
          (f) =>
              f.isDeleted == 0 &&
              (effectiveWorkspaceId == null ||
                  f.workspaceId == effectiveWorkspaceId),
        )
        .toList();
    final folderById = {for (final f in folders) f.id: f};
    final counts = <String, int>{};
    for (final v in controller.visibleViews) {
      if (effectiveWorkspaceId != null &&
          v.doc.workspaceId != effectiveWorkspaceId) {
        continue;
      }
      // Recursive descendant totals: a document counts in its folder and all
      // ancestor folders shown in the tree.
      var fid = v.doc.folderId;
      var guard = 0;
      while (fid != null && guard++ < 128) {
        counts[fid] = (counts[fid] ?? 0) + 1;
        fid = folderById[fid]?.parentId;
      }
    }

    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: 'Архив документов',
                  subtitle: 'Иерархия папок, умные подборки, полнотекстовый поиск по OCR и автосортировка',
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const PcConnectionBadge(),
                    FilledButton.icon(
                      onPressed: () => _createArchiveDocument(controller),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Документ в архив'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => showBulkImportDialog(
                        context,
                        rootFolderId: _selectedFolderId,
                        workspaceId: effectiveWorkspaceId,
                      ),
                      icon: const Icon(
                        Icons.drive_folder_upload_outlined,
                        size: 17,
                      ),
                      label: const Text('Импорт папки'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => showDryRunSortDialog(context),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                      label: const Text('Автосортировка'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => showFolderSetsDialog(context),
                      icon: const Icon(
                        Icons.create_new_folder_outlined,
                        size: 16,
                      ),
                      label: const Text('Сеты'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => showSemanticGroupingDialog(context),
                      icon: const Icon(Icons.hub_outlined, size: 16),
                      label: const Text('По смыслу'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('archive-ask-ai-btn'),
                      onPressed: docs.isEmpty
                          ? null
                          : () async {
                              final contexts = <({String id, String title, String snippet})>[];
                              for (final v in docs.take(12)) {
                                final parts = <String>[];
                                for (final a in v.attachments) {
                                  final t = (await controller.repo.readOcrText(a) ?? '').trim();
                                  if (t.isNotEmpty) parts.add(t);
                                }
                                final ocr = parts.join('\n');
                                contexts.add((
                                  id: v.id,
                                  title: v.doc.title,
                                  snippet: ocr.isNotEmpty
                                      ? ocr
                                      : [
                                          v.doc.category ?? '',
                                          v.doc.issuer ?? '',
                                          v.doc.docNumber ?? '',
                                          v.doc.notes ?? '',
                                        ].where((s) => s.isNotEmpty).join(' · '),
                                ));
                              }
                              if (!context.mounted) return;
                              await showAiVaultQaDialog(
                                context,
                                heading: _selectedFolderId == null
                                    ? 'ИИ по архиву'
                                    : 'ИИ по папке',
                                contexts: contexts,
                              );
                            },
                      icon: const Icon(Icons.psychology_outlined, size: 16),
                      label: const Text('Спросить ИИ'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('archive-destruction-act-btn'),
                      onPressed: docs.isEmpty
                          ? null
                          : () async {
                              final expired = docs
                                  .where((v) =>
                                      v.doc.retentionUntil != null &&
                                      DateTime.fromMillisecondsSinceEpoch(
                                        v.doc.retentionUntil!,
                                      ).isBefore(DateTime.now()))
                                  .toList();
                              final target = expired.isNotEmpty ? expired : docs;
                              final bytes = await controller
                                  .buildDestructionActPdf(
                                    target,
                                    actNumber:
                                        '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}',
                                  );
                              final stamp = formatIsoDate(DateTime.now());
                              final saved = await saveBytesInteractive(
                                fileName: 'akt_unichtozheniya_$stamp.pdf',
                                bytes: bytes,
                                mimeType: 'application/pdf',
                                dialogTitle: 'Сохранить акт об уничтожении (PDF)',
                              );
                              if (saved && context.mounted) {
                                showSnack(
                                  context,
                                  'Акт об уничтожении сохранён (${target.length} док.).',
                                );
                              }
                            },
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                      label: const Text('Акт уничтожения (PDF)'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/archive/routing'),
                      icon: const Icon(Icons.rule_rounded, size: 17),
                      label: const Text('Правила'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _selectedFolderId == null
                          ? null
                          : () => controller.enterInspectionForFolder(
                              _selectedFolderId!,
                            ),
                      icon: const Icon(Icons.visibility_outlined, size: 17),
                      label: const Text('Режим показа'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('archive-folder-privacy-btn'),
                      onPressed: _selectedFolderId == null
                          ? null
                          : () async {
                              final fid = _selectedFolderId!;
                              var tier = AiPrivacyTier.airgappedLocalOnly;
                              final termsCtrl = TextEditingController();
                              final chosen = await showDialog<AiPrivacyTier>(
                                context: context,
                                builder: (ctx) => StatefulBuilder(
                                  builder: (ctx, setLocal) => AlertDialog(
                                    title: const Text(
                                      'Приватность папки для ИИ',
                                    ),
                                    content: SizedBox(
                                      width: 440,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          for (final t in AiPrivacyTier.values)
                                            RadioListTile<AiPrivacyTier>(
                                              value: t,
                                              groupValue: tier,
                                              title: Text(t.labelRu),
                                              subtitle: Text(t.dbValue),
                                              onChanged: (v) {
                                                if (v != null) {
                                                  setLocal(() => tier = v);
                                                }
                                              },
                                            ),
                                          TextField(
                                            controller: termsCtrl,
                                            decoration: const InputDecoration(
                                              labelText:
                                                  'Доп. стоп-слова через запятую',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('Отмена'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, tier),
                                        child: const Text('Сохранить'),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                              final terms = termsCtrl.text
                                  .split(',')
                                  .map((e) => e.trim())
                                  .where((e) => e.isNotEmpty)
                                  .toList();
                              termsCtrl.dispose();
                              if (chosen == null || !context.mounted) return;
                              await controller.setPrivacyRule(
                                scopeType: 'FOLDER',
                                scopeId: fid,
                                tier: chosen,
                                customRedactionTerms: terms,
                              );
                              if (context.mounted) {
                                showSnack(
                                  context,
                                  'Политика папки обновлена: ${chosen.labelRu}',
                                );
                              }
                            },
                      icon: const Icon(Icons.security_rounded, size: 17),
                      label: const Text('Приватность ИИ'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => showImportPresetsDialog(context),
                      icon: const Icon(Icons.category_outlined, size: 17),
                      label: const Text('Пресеты'),
                    ),
                    OutlinedButton.icon(
                      onPressed: controller.busy
                          ? null
                          : () async {
                              final res = await controller
                                  .populateStarterWorkspace();
                              if (res != null && context.mounted) {
                                showSnack(context, res.summary);
                              }
                            },
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                      label: const Text('Готовый комплект'),
                    ),
                    OutlinedButton.icon(
                      onPressed: controller.lastRoutingBatchId == null
                          ? null
                          : () async {
                              await controller.undoRoutingBatch(
                                controller.lastRoutingBatchId!,
                              );
                              if (context.mounted) {
                                showSnack(
                                  context,
                                  'Последняя сортировка отменена.',
                                );
                              }
                            },
                      icon: const Icon(Icons.undo_rounded, size: 17),
                      label: const Text('Отменить'),
                    ),
                    IconButton(
                      tooltip: 'Поиск дубликатов и пустых карточек',
                      onPressed: () => context.go('/duplicates'),
                      icon: const Icon(Icons.file_copy_outlined),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 282,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (controller.visibleWorkspaces.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.workspaces_outline,
                                      size: 16,
                                      color: theme.colorScheme.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: DropdownButtonHideUnderline(
                                        child: DropdownButton<String>(
                                          key: const Key(
                                            'archive-workspace-selector',
                                          ),
                                          isExpanded: true,
                                          isDense: true,
                                          value: effectiveWorkspaceId,
                                          items: [
                                            for (final w
                                                in controller.visibleWorkspaces)
                                              DropdownMenuItem(
                                                value: w.id,
                                                child: Text(
                                                  w.name,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                          ],
                                          onChanged: (v) => setState(() {
                                            _workspaceId = v;
                                            _selectedFolderId = null;
                                            _selectedDocId = null;
                                            _smartFilter = null;
                                            _smartName = null;
                                          }),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Папки',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Новая папка',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _createFolder(controller),
                                  icon: const Icon(
                                    Icons.create_new_folder_outlined,
                                    size: 19,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Свойства папки (имя, иконка, цвет)',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _selectedFolderId == null
                                      ? null
                                      : () => _editFolderProperties(
                                          controller,
                                          _selectedFolderId!,
                                        ),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Закрепить папку офлайн',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _selectedFolderId == null
                                      ? null
                                      : () => _toggleFolderPin(
                                          controller,
                                          _selectedFolderId!,
                                        ),
                                  icon: Icon(
                                    (controller.archiveFolders
                                                    .where(
                                                      (f) =>
                                                          f.id ==
                                                          _selectedFolderId,
                                                    )
                                                    .firstOrNull
                                                    ?.isPinnedOffline ??
                                                0) ==
                                            1
                                        ? Icons.push_pin_rounded
                                        : Icons.push_pin_outlined,
                                    size: 18,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Удалить выбранную папку',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _selectedFolderId == null
                                      ? null
                                      : () => _deleteFolder(
                                          controller,
                                          _selectedFolderId!,
                                        ),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                  ),
                                ),
                              ],
                            ),
                            Expanded(
                              child: SingleChildScrollView(
                                child: SizedBox(
                                  height: 320,
                                  child: FolderTreeWidget(
                                    folders: folders,
                                    selectedId: _smartFilter == null
                                        ? _selectedFolderId
                                        : null,
                                    workspaceId: effectiveWorkspaceId,
                                    counts: counts,
                                    onSelected: (id) => setState(() {
                                      _selectedFolderId = id;
                                      _smartFilter = null;
                                      _smartName = null;
                                    }),
                                    onDocumentDropped: (docId, folderId) =>
                                        _moveDoc(controller, docId, folderId),
                                    onFolderDropped:
                                        (folderId, parentId) async {
                                          try {
                                            await controller.archiveRepo
                                                .updateFolder(
                                                  folderId,
                                                  parentId: parentId,
                                                  clearParent: parentId == null,
                                                );
                                            await controller.refresh();
                                          } catch (e) {
                                            if (context.mounted) {
                                              showSnack(
                                                context,
                                                '$e',
                                                error: true,
                                              );
                                            }
                                          }
                                        },
                                  ),
                                ),
                              ),
                            ),
                            const Divider(),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Умные папки',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Конструктор умной папки',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      _buildSmartFolder(controller),
                                  icon: const Icon(
                                    Icons.bookmark_add_outlined,
                                    size: 18,
                                  ),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                _smartChip(
                                  'Без бумажного оригинала',
                                  const SmartFolderQuery(
                                    onlyWithoutPaper: true,
                                  ),
                                ),
                                _smartChip(
                                  'Закреплённые офлайн',
                                  const SmartFolderQuery(
                                    pinnedOfflineOnly: true,
                                  ),
                                ),
                                _smartChip(
                                  'Неподтверждённые автопереносы',
                                  const SmartFolderQuery(
                                    routingUnconfirmed: true,
                                  ),
                                ),
                                _smartChip(
                                  'К утилизации / пересмотру',
                                  const SmartFolderQuery(
                                    retentionDueOnly: true,
                                  ),
                                ),
                                _smartChip(
                                  'Все чеки за год',
                                  const SmartFolderQuery(
                                    text: 'чек',
                                    createdWithinDays: 365,
                                  ),
                                ),
                                for (final sf in controller.smartFolders.where(
                                  (sf) =>
                                      effectiveWorkspaceId == null ||
                                      sf.workspaceId == effectiveWorkspaceId,
                                ))
                                  InputChip(
                                    label: Text(
                                      sf.name,
                                      style: theme.textTheme.labelSmall,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    avatar: const Icon(
                                      Icons.auto_awesome_outlined,
                                      size: 13,
                                    ),
                                    selected: _smartName == sf.name,
                                    onPressed: () => setState(() {
                                      _smartFilter = SmartFolderQuery.decode(
                                        sf.filterQueryJson,
                                      );
                                      _smartName = sf.name;
                                    }),
                                    onDeleted: () async {
                                      await controller.archiveRepo
                                          .deleteSmartFolder(sf.id);
                                      await controller.refresh();
                                      if (mounted && _smartName == sf.name) {
                                        setState(() {
                                          _smartFilter = null;
                                          _smartName = null;
                                        });
                                      }
                                    },
                                  ),
                              ],
                            ),
                            if (_smartName != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Фильтр: $_smartName',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                          ],
                        ),
                      ),
                      VerticalDivider(
                        width: 20,
                        color: theme.colorScheme.outlineVariant.withValues(
                          alpha: 0.6,
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              key: const Key('archive-search-field'),
                              controller: _searchCtrl,
                              onChanged: _onSearchChanged,
                              decoration: InputDecoration(
                                hintText: 'Поиск по названию, реквизитам, месту хранения, тегам и OCR-тексту…',
                                prefixIcon: const Icon(Icons.search_rounded),
                                suffixIcon: _searchCtrl.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Очистить',
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          _onSearchChanged('');
                                        },
                                        icon: const Icon(Icons.close_rounded),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                ChoiceChip(
                                  label: const Text(
                                    'Текущая папка (+ подпапки)',
                                  ),
                                  selected: _scope == 'folder',
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) =>
                                      setState(() => _scope = 'folder'),
                                ),
                                ChoiceChip(
                                  label: const Text('Весь Архив'),
                                  selected: _scope == 'archive',
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) =>
                                      setState(() => _scope = 'archive'),
                                ),
                                ChoiceChip(
                                  label: const Text('Радар + Архив'),
                                  selected: _scope == 'all',
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) =>
                                      setState(() => _scope = 'all'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Документов: ${docs.length}${_selectedFolderId == null ? '' : ' · ${controller.archiveFolderPath(_selectedFolderId) ?? ''}'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: theme
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                ),
                                SegmentedButton<String>(
                                  showSelectedIcon: false,
                                  style: SegmentedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                  segments: const [
                                    ButtonSegment(
                                      value: 'table',
                                      icon: Icon(
                                        Icons.view_list_rounded,
                                        size: 16,
                                      ),
                                      label: Text('Таблица'),
                                    ),
                                    ButtonSegment(
                                      value: 'grid',
                                      icon: Icon(
                                        Icons.grid_view_rounded,
                                        size: 16,
                                      ),
                                      label: Text('Плитка'),
                                    ),
                                    ButtonSegment(
                                      value: 'timeline',
                                      icon: Icon(
                                        Icons.timeline_rounded,
                                        size: 16,
                                      ),
                                      label: Text('Лента'),
                                    ),
                                  ],
                                  selected: {_mode},
                                  onSelectionChanged: (s) =>
                                      setState(() => _mode = s.first),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Expanded(
                              child: docs.isEmpty
                                  ? EmptyState(
                                      icon: Icons.folder_off_outlined,
                                      title: 'В архиве пока ничего нет',
                                      message: 'Импортируйте папку с документами или подключите готовые пресеты категорий (ПБ, ТБ, ГО и ЧС, Договоры, Личное).',
                                      action: FilledButton.icon(
                                        onPressed: () =>
                                            showImportPresetsDialog(context),
                                        icon: const Icon(
                                          Icons.category_outlined,
                                          size: 17,
                                        ),
                                        label: const Text('Подключить пресеты'),
                                      ),
                                    )
                                  : KeyedSubtree(
                                      key: Key('archive-mode-$_mode'),
                                      child: _buildDocsList(
                                        context,
                                        controller,
                                        docs,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                      if (selected != null) ...[
                        VerticalDivider(
                          width: 20,
                          color: theme.colorScheme.outlineVariant.withValues(
                            alpha: 0.6,
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: _PreviewPane(
                            controller: controller,
                            view: selected,
                            snippet: _snippets[selected.id]?.snippet,
                            onClose: () =>
                                setState(() => _selectedDocId = null),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _smartChip(String label, SmartFolderQuery query) {
    final active = _smartFilter != null && _smartName == label;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11.5)),
      selected: active,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() {
        if (active) {
          _smartFilter = null;
          _smartName = null;
        } else {
          _smartFilter = query;
          _smartName = label;
        }
      }),
    );
  }

  Widget _buildDocsList(
    BuildContext context,
    AppController controller,
    List<DocumentView> docs,
  ) {
    if (_mode == 'grid') {
      return GridView.builder(
        padding: const EdgeInsets.only(bottom: 12),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 190,
          childAspectRatio: 0.86,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: docs.length,
        itemBuilder: (context, i) => _gridTile(context, controller, docs[i]),
      );
    }
    if (_mode == 'timeline') {
      final groups = <String, List<DocumentView>>{};
      for (final v in docs) {
        final date =
            msToDate(v.doc.issueDate) ??
            msToDate(v.doc.createdAt) ??
            DateTime.now();
        final key = '${date.year} · ${_monthRu(date.month)}';
        groups.putIfAbsent(key, () => []).add(v);
      }
      final keys = groups.keys.toList();
      return ListView.builder(
        padding: const EdgeInsets.only(bottom: 12),
        itemCount: keys.length,
        itemBuilder: (context, i) {
          final k = keys[i];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 16,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      k,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${groups[k]!.length}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              for (final v in groups[k]!) _docRow(context, controller, v),
              const SizedBox(height: 4),
            ],
          );
        },
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: docs.length,
      itemBuilder: (context, i) => _docRow(context, controller, docs[i]),
    );
  }

  Widget _docRow(
    BuildContext context,
    AppController controller,
    DocumentView view,
  ) {
    final theme = Theme.of(context);
    final selected = _selectedDocId == view.id;
    final snippet = _snippets[view.id]?.snippet;
    final folderPath =
        controller.archiveFolderPath(view.doc.folderId) ?? 'Без папки';
    final titleChild = Row(
      children: [
        if (view.isArchived)
          Padding(
            padding: const EdgeInsets.only(right: 5),
            child: Icon(
              Icons.inventory_2_rounded,
              size: 14,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        Expanded(
          child: Text(
            view.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    return Draggable<ArchiveDocumentDragData>(
      data: ArchiveDocumentDragData(documentId: view.id, title: view.title),
      feedback: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(view.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.4,
        child: _rowCard(
          context,
          view,
          selected,
          titleChild,
          folderPath,
          snippet,
          theme,
        ),
      ),
      child: _rowCard(
        context,
        view,
        selected,
        titleChild,
        folderPath,
        snippet,
        theme,
      ),
    );
  }

  Widget _rowCard(
    BuildContext context,
    DocumentView view,
    bool selected,
    Widget titleChild,
    String folderPath,
    String? snippet,
    ThemeData theme,
  ) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 6),
      color: selected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
          : theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          setState(() => _selectedDocId = view.id);
          final primary = view.attachments
              .where((a) => a.isDeleted == 0)
              .firstOrNull;
          if (primary != null && (primary.thumbBlobUuid ?? '').isEmpty) {
            unawaited(
              AppScope.read(context).ensureAttachmentThumbnail(primary.id),
            );
          }
        },
        onLongPress: () {
          final controller = AppScope.read(context);
          controller.toggleBundleTray(view.id);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: titleChild),
                  const SizedBox(width: 6),
                  if (view.doc.routingConfirmed == 0)
                    Tooltip(
                      message: 'Автоперенос не подтверждён',
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        size: 15,
                        color: theme.colorScheme.tertiary,
                      ),
                    ),
                  if (view.doc.isLocked == 1)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(
                        Icons.lock_rounded,
                        size: 14,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  if (view.isPinnedOffline == 1)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(
                        Icons.push_pin_rounded,
                        size: 14,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  const SizedBox(width: 4),
                  StatusPill(status: view.status, compact: true),
                  IconButton(
                    tooltip: 'В сборку пакета',
                    visualDensity: VisualDensity.compact,
                    iconSize: 17,
                    onPressed: () =>
                        AppScope.read(context).toggleBundleTray(view.id),
                    icon: Icon(
                      AppScope.of(context).bundleTrayIds.contains(view.id)
                          ? Icons.bookmark_added_rounded
                          : Icons.bookmark_add_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(
                    Icons.folder_outlined,
                    size: 13,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      folderPath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if ((view.doc.inventoryCode ?? '').isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(
                      view.doc.inventoryCode!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
              if (snippet != null && snippet.isNotEmpty) ...[
                const SizedBox(height: 4),
                SnippetHighlight(snippet: snippet, maxLines: 2),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _gridTile(
    BuildContext context,
    AppController controller,
    DocumentView view,
  ) {
    final theme = Theme.of(context);
    final primary = view.attachments.where((a) => a.isDeleted == 0).firstOrNull;
    final selected = _selectedDocId == view.id;
    return Draggable<ArchiveDocumentDragData>(
      data: ArchiveDocumentDragData(documentId: view.id, title: view.title),
      feedback: Material(
        elevation: 4,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text(view.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
      child: Card(
        elevation: 0,
        color: selected
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
            : theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _selectedDocId = view.id),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      color: theme.colorScheme.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: primary == null
                          ? Icon(
                              Icons.description_outlined,
                              size: 38,
                              color: theme.colorScheme.onSurfaceVariant,
                            )
                          : _ThumbView(
                              controller: controller,
                              attachment: primary,
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  view.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        (view.doc.issueDate != null
                            ? formatDate(msToDate(view.doc.issueDate)!)
                            : formatDate(
                                msToDate(view.doc.createdAt) ?? DateTime.now(),
                              )),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                    if ((view.doc.inventoryCode ?? '').isNotEmpty)
                      Text(
                        view.doc.inventoryCode!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _monthRu(int month) => const [
    'январь',
    'февраль',
    'март',
    'апрель',
    'май',
    'июнь',
    'июль',
    'август',
    'сентябрь',
    'октябрь',
    'ноябрь',
    'декабрь',
  ][(month - 1).clamp(0, 11)];
}

/// Renders FTS5 snippet markers `[[...]]` with primary highlight.
class SnippetHighlight extends StatelessWidget {
  const SnippetHighlight({
    super.key,
    required this.snippet,
    this.maxLines = 2,
    this.style,
  });

  final String snippet;
  final int maxLines;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base =
        style ??
        theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
    final spans = <InlineSpan>[];
    var cursor = 0;
    while (cursor < snippet.length) {
      final start = snippet.indexOf('[[', cursor);
      if (start < 0) {
        spans.add(TextSpan(text: snippet.substring(cursor)));
        break;
      }
      if (start > cursor) {
        spans.add(TextSpan(text: snippet.substring(cursor, start)));
      }
      final end = snippet.indexOf(']]', start + 2);
      if (end < 0) {
        spans.add(TextSpan(text: snippet.substring(start)));
        break;
      }
      spans.add(
        TextSpan(
          text: snippet.substring(start + 2, end),
          style: base?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w800,
            backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.12),
          ),
        ),
      );
      cursor = end + 2;
    }
    return Text.rich(
      TextSpan(style: base, children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _ThumbView extends StatelessWidget {
  const _ThumbView({required this.controller, required this.attachment});
  final AppController controller;
  final Attachment attachment;

  @override
  Widget build(BuildContext context) {
    final thumb = attachment.thumbBlobUuid;
    if (thumb == null ||
        thumb.isEmpty ||
        !controller.repo.blobs.exists(thumb)) {
      return Icon(
        Icons.description_outlined,
        size: 38,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
    }
    return FutureBuilder<Uint8List>(
      future: controller.repo.blobs.decryptBytes(thumb, controller.repo.dek),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null || bytes.isEmpty) {
          return Icon(
            Icons.description_outlined,
            size: 38,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          );
        }
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) =>
              const Icon(Icons.image_not_supported_outlined),
        );
      },
    );
  }
}

class _PreviewPane extends StatelessWidget {
  const _PreviewPane({
    required this.controller,
    required this.view,
    required this.snippet,
    required this.onClose,
  });

  final AppController controller;
  final DocumentView view;
  final String? snippet;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = view.attachments.where((a) => a.isDeleted == 0).firstOrNull;
    final folder = controller.archiveFolderPath(view.doc.folderId);
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Предпросмотр',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Закрыть предпросмотр',
              visualDensity: VisualDensity.compact,
              onPressed: onClose,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
        Container(
          height: 220,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          child: primary == null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.description_outlined,
                      size: 44,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 6),
                    Text('Нет вложений', style: theme.textTheme.labelSmall),
                  ],
                )
              : _DocumentPagePreview(
                  controller: controller,
                  attachment: primary,
                ),
        ),
        const SizedBox(height: 10),
        Text(
          view.title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            StatusPill(status: view.status, compact: true),
            if (view.isArchived)
              const Chip(
                label: Text('Архив'),
                visualDensity: VisualDensity.compact,
              ),
            if (view.doc.isLocked == 1)
              Chip(
                avatar: Icon(
                  Icons.lock_rounded,
                  size: 14,
                  color: theme.colorScheme.error,
                ),
                label: const Text('Legal Hold'),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (folder != null) InfoRow(label: 'Папка', value: folder),
        if ((view.doc.issuer ?? '').isNotEmpty)
          InfoRow(label: 'Отправитель', value: view.doc.issuer!),
        if ((view.doc.docNumber ?? '').isNotEmpty)
          InfoRow(label: 'Номер', value: view.doc.docNumber!),
        if ((view.doc.inventoryCode ?? '').isNotEmpty)
          InfoRow(label: 'Инв. код', value: view.doc.inventoryCode!),
        if ((view.doc.physicalLocation ?? '').isNotEmpty)
          InfoRow(label: 'Место хранения', value: view.doc.physicalLocation!),
        if (primary != null)
          InfoRow(
            label: 'Вложение',
            value:
                '${primary.originalFilename} · ${(primary.sizeBytes / 1024).toStringAsFixed(0)} КБ',
          ),
        if (snippet != null && snippet!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Фрагмент OCR',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          SnippetHighlight(snippet: snippet!, maxLines: 8),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            FilledButton.icon(
              onPressed: () => context.go('/doc/${view.id}'),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Открыть'),
            ),
            if (!view.isArchived)
              OutlinedButton.icon(
                onPressed: controller.busy
                    ? null
                    : () async {
                        await controller.archiveDocumentToFolder(
                          view.id,
                          folderId: view.doc.folderId,
                        );
                      },
                icon: const Icon(Icons.inventory_2_outlined, size: 16),
                label: const Text('В архив'),
              )
            else
              OutlinedButton.icon(
                onPressed: controller.busy
                    ? null
                    : () => controller.unarchiveDocument(view.id),
                icon: const Icon(Icons.unarchive_outlined, size: 16),
                label: const Text('Разархивировать'),
              ),
            OutlinedButton.icon(
              onPressed: () async {
                final folderId = await showArchiveFolderPicker(
                  context,
                  controller.archiveFolders,
                  selectedId: view.doc.folderId,
                  workspaceId: view.doc.workspaceId,
                  title: 'Переместить документ',
                );
                if (folderId == null) return;
                await controller.moveDocumentToFolder(
                  view.id,
                  folderId == '__root__' ? null : folderId,
                );
              },
              icon: const Icon(Icons.drive_file_move_outlined, size: 16),
              label: const Text('Переместить'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final pinned = view.doc.isPinnedOffline != 1;
                await controller.setDocumentPinnedOffline(view.id, pinned);
              },
              icon: Icon(
                view.doc.isPinnedOffline == 1
                    ? Icons.push_pin_rounded
                    : Icons.push_pin_outlined,
                size: 16,
              ),
              label: Text(
                view.doc.isPinnedOffline == 1
                    ? 'Открепить'
                    : 'Закрепить офлайн',
              ),
            ),
            if (primary != null)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          OnDemandPdfViewerScreen(attachmentId: primary.id),
                    ),
                  );
                },
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: const Text('Просмотр'),
              ),
          ],
        ),
      ],
    );
  }
}

/// Convenience helper for decoding JSON custom fields (used in tests).
Map<String, dynamic> decodeArchiveJson(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const {};
  try {
    final v = jsonDecode(raw);
    return v is Map ? v.cast<String, dynamic>() : const {};
  } catch (_) {
    return const {};
  }
}

class _FolderPropertiesDialog extends StatefulWidget {
  const _FolderPropertiesDialog({required this.folder});
  final ArchiveFolder folder;

  @override
  State<_FolderPropertiesDialog> createState() =>
      _FolderPropertiesDialogState();
}

class _FolderPropertiesDialogState extends State<_FolderPropertiesDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late String _icon;
  late String _color;
  String? _error;

  static const _icons = <String, String>{
    'inventory_2': 'Папка',
    'local_fire_department': 'Пожарная безопасность',
    'sensors': 'Датчики / АПС',
    'school': 'Обучение',
    'description': 'Документы',
    'build': 'Испытания / сервис',
    'security': 'Безопасность',
    'gavel': 'Проверки / предписания',
    'verified_user': 'Аттестация',
    'scanner': 'Оборудование',
    'mail': 'Переписка',
    'groups': 'Формирования',
    'health_and_safety': 'ГО и ЧС',
    'crisis_alert': 'Комиссии / учения',
    'handshake': 'Договоры',
    'directions_car': 'Авто',
    'home_work': 'Недвижимость',
    'medical_services': 'Медицина',
  };

  static const _colors = <String>[
    '#175CD3',
    '#0E9384',
    '#B42318',
    '#B54708',
    '#5925DC',
    '#3538CD',
    '#6D28D9',
    '#475467',
  ];

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.folder.name);
    _description = TextEditingController(text: widget.folder.description ?? '');
    _icon = _icons.containsKey(widget.folder.icon)
        ? widget.folder.icon!
        : 'inventory_2';
    final rawColor = (widget.folder.colorHex ?? '').toUpperCase();
    _color = _colors.contains(rawColor) ? rawColor : _colors.first;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Свойства папки'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Название *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _description,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Описание'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _icon,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Иконка',
                  prefixIcon: Icon(Icons.category_outlined, size: 18),
                ),
                items: [
                  for (final e in _icons.entries)
                    DropdownMenuItem(
                      value: e.key,
                      child: Row(
                        children: [
                          Icon(archiveIconFor(e.key), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              e.value,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _icon = v ?? 'inventory_2'),
              ),
              const SizedBox(height: 12),
              Text('Цвет папки', style: theme.textTheme.labelMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final hex in _colors)
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => setState(() => _color = hex),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: archiveColorFromHex(hex),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _color == hex
                                ? theme.colorScheme.onSurface
                                : theme.colorScheme.outlineVariant,
                            width: _color == hex ? 3 : 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            if (name.isEmpty) {
              setState(() => _error = 'Укажите название папки.');
              return;
            }
            Navigator.pop(context, (
              name: name,
              description: _description.text.trim(),
              icon: _icon,
              colorHex: _color,
            ));
          },
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}

class _SmartFolderBuilderDialog extends StatefulWidget {
  const _SmartFolderBuilderDialog({
    required this.initialName,
    required this.initialQuery,
  });
  final String initialName;
  final SmartFolderQuery initialQuery;

  @override
  State<_SmartFolderBuilderDialog> createState() =>
      _SmartFolderBuilderDialogState();
}

class _SmartFolderBuilderDialogState extends State<_SmartFolderBuilderDialog> {
  late final TextEditingController _name;
  late final TextEditingController _text;
  late final TextEditingController _tags;
  String? _docType;
  String? _physicalStatus;
  bool _withoutPaper = false;
  bool _pinned = false;
  bool _unconfirmed = false;
  bool _retentionDue = false;
  bool _legalHold = false;
  bool _archivedOnly = false;
  bool _includeArchived = true;
  int? _createdWithinDays;
  String? _folderId;
  String? _error;

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery;
    _name = TextEditingController(
      text: widget.initialName.trim().isEmpty
          ? 'Умная папка'
          : widget.initialName.trim(),
    );
    _text = TextEditingController(text: q.text);
    _tags = TextEditingController(text: q.tags.join(', '));
    _docType = q.docType;
    _physicalStatus = q.physicalStatus;
    _withoutPaper = q.onlyWithoutPaper;
    _pinned = q.pinnedOfflineOnly;
    _unconfirmed = q.routingUnconfirmed;
    _retentionDue = q.retentionDueOnly;
    _legalHold = q.legalHoldOnly;
    _archivedOnly = q.archivedOnly;
    _includeArchived = q.includeArchived;
    _createdWithinDays = q.createdWithinDays;
    _folderId = q.folderId;
  }

  @override
  void dispose() {
    _name.dispose();
    _text.dispose();
    _tags.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Конструктор умной папки'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Название умной папки *',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _text,
                decoration: const InputDecoration(
                  labelText: 'Поиск по названию/реквизитам/месту',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _tags,
                decoration: const InputDecoration(
                  labelText: 'Теги (через запятую)',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _docType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Тип документа',
                      ),
                      items: const [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Любой'),
                        ),
                        DropdownMenuItem<String?>(
                          value: 'standard',
                          child: Text('Стандартный'),
                        ),
                        DropdownMenuItem<String?>(
                          value: 'prescription',
                          child: Text('Предписание'),
                        ),
                        DropdownMenuItem<String?>(
                          value: 'correspondence',
                          child: Text('Переписка'),
                        ),
                        DropdownMenuItem<String?>(
                          value: 'contract',
                          child: Text('Договор / контракт'),
                        ),
                        DropdownMenuItem<String?>(
                          value: 'recurring',
                          child: Text('Периодический'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _docType = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _physicalStatus,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Бумажный оригинал',
                      ),
                      items: const [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Любой'),
                        ),
                        DropdownMenuItem<String?>(
                          value: 'on_hand',
                          child: Text('Есть на руках'),
                        ),
                        DropdownMenuItem<String?>(
                          value: 'handed_over',
                          child: Text('Передан'),
                        ),
                        DropdownMenuItem<String?>(
                          value: 'digital_only',
                          child: Text('Только электронный'),
                        ),
                        DropdownMenuItem<String?>(
                          value: 'lost',
                          child: Text('Утерян'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _physicalStatus = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilterChip(
                    label: const Text('Без бумаги'),
                    selected: _withoutPaper,
                    onSelected: (v) => setState(() => _withoutPaper = v),
                  ),
                  FilterChip(
                    label: const Text('Закреплён офлайн'),
                    selected: _pinned,
                    onSelected: (v) => setState(() => _pinned = v),
                  ),
                  FilterChip(
                    label: const Text('Неподтверждённый авто­перенос'),
                    selected: _unconfirmed,
                    onSelected: (v) => setState(() => _unconfirmed = v),
                  ),
                  FilterChip(
                    label: const Text('К утилизации'),
                    selected: _retentionDue,
                    onSelected: (v) => setState(() => _retentionDue = v),
                  ),
                  FilterChip(
                    label: const Text('Legal Hold'),
                    selected: _legalHold,
                    onSelected: (v) => setState(() => _legalHold = v),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Только из Архива'),
                value: _archivedOnly,
                onChanged: (v) => setState(() => _archivedOnly = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Включать архивные документы'),
                value: _includeArchived,
                onChanged: (v) => setState(() => _includeArchived = v),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Создано:', style: theme.textTheme.labelMedium),
                  ChoiceChip(
                    label: const Text('Любое время'),
                    selected: _createdWithinDays == null,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) =>
                        setState(() => _createdWithinDays = null),
                  ),
                  ChoiceChip(
                    label: const Text('За год'),
                    selected: _createdWithinDays == 365,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _createdWithinDays = 365),
                  ),
                  ChoiceChip(
                    label: const Text('За 30 дней'),
                    selected: _createdWithinDays == 30,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _createdWithinDays = 30),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            if (name.isEmpty) {
              setState(() => _error = 'Укажите название умной папки.');
              return;
            }
            final tags = _tags.text
                .split(RegExp(r'[,\n]'))
                .map((e) => e.trim().replaceAll('#', ''))
                .where((e) => e.isNotEmpty)
                .toList();
            Navigator.pop(context, (
              name: name,
              query: SmartFolderQuery(
                text: _text.text.trim(),
                tags: tags,
                docType: _docType,
                folderId: _folderId,
                archivedOnly: _archivedOnly,
                includeArchived: _includeArchived,
                physicalStatus: _physicalStatus,
                onlyWithoutPaper: _withoutPaper,
                routingUnconfirmed: _unconfirmed,
                pinnedOfflineOnly: _pinned,
                retentionDueOnly: _retentionDue,
                createdWithinDays: _createdWithinDays,
                legalHoldOnly: _legalHold,
              ),
            ));
          },
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}

class _DocumentPagePreview extends StatefulWidget {
  const _DocumentPagePreview({
    required this.controller,
    required this.attachment,
  });
  final AppController controller;
  final Attachment attachment;

  @override
  State<_DocumentPagePreview> createState() => _DocumentPagePreviewState();
}

class _DocumentPagePreviewState extends State<_DocumentPagePreview> {
  Future<Uint8List?>? _future;

  @override
  void initState() {
    super.initState();
    _future = _render();
  }

  @override
  void didUpdateWidget(covariant _DocumentPagePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.id != widget.attachment.id ||
        oldWidget.attachment.blobUuid != widget.attachment.blobUuid ||
        oldWidget.attachment.thumbBlobUuid != widget.attachment.thumbBlobUuid) {
      _future = _render();
    }
  }

  Future<Uint8List?> _render() async {
    final repo = widget.controller.repo;
    if (!repo.blobs.exists(widget.attachment.blobUuid)) return null;
    try {
      return await PagePreviewService.renderBlobPage(
        blobs: repo.blobs,
        dek: repo.dek,
        blobUuid: widget.attachment.blobUuid,
        filename: widget.attachment.originalFilename,
        mimeType: widget.attachment.mimeType,
        pageIndex: 0,
        dpi: 110,
        format: 'webp',
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null || bytes.isEmpty) {
          return _ThumbView(
            controller: widget.controller,
            attachment: widget.attachment,
          );
        }
        return Image.memory(
          bytes,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _ThumbView(
            controller: widget.controller,
            attachment: widget.attachment,
          ),
        );
      },
    );
  }
}
