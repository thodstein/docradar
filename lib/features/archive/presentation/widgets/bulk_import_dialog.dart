import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../app/scope.dart';
import '../../../../core/archive/bulk_import_service.dart';
import '../../../../features/archive/domain/bulk_import_state.dart';
import '../../../../ui/widgets/common.dart';

Future<BulkImportState?> showBulkImportDialog(
  BuildContext context, {
  String? initialPath,
  String? rootFolderId,
  String? workspaceId,
}) => showDialog<BulkImportState>(
  context: context,
  barrierDismissible: false,
  builder: (_) => BulkImportDialog(
    initialPath: initialPath,
    rootFolderId: rootFolderId,
    workspaceId: workspaceId,
  ),
);

class BulkImportDialog extends StatefulWidget {
  const BulkImportDialog({
    super.key,
    this.initialPath,
    this.rootFolderId,
    this.workspaceId,
  });
  final String? initialPath;
  final String? rootFolderId;
  final String? workspaceId;

  @override
  State<BulkImportDialog> createState() => _BulkImportDialogState();
}

class _BulkImportDialogState extends State<BulkImportDialog> {
  final _pathCtrl = TextEditingController();
  BulkImportPreview? _preview;
  BulkImportState? _state;
  BulkImportControl? _control;
  bool _preserveStructure = true;
  bool _autoSort = true;
  bool _queueOcr = true;
  bool _toArchive = true;
  bool _busy = false;
  bool _defaultsLoaded = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_defaultsLoaded) return;
    _defaultsLoaded = true;
    final settings = AppScope.read(context).settings;
    _autoSort = settings.archiveAutoRouteEnabled;
    _queueOcr = settings.ocrAutoOnImport;
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPath?.trim() ?? '';
    if (initial.isNotEmpty) {
      _pathCtrl.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scan(initial));
    }
  }

  @override
  void dispose() {
    _pathCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFolder() async {
    try {
      final dir = await FilePicker.getDirectoryPath(
        dialogTitle: 'Выберите папку для импорта в архив',
      );
      if (dir == null || dir.trim().isEmpty) return;
      _pathCtrl.text = dir;
      await _scan(dir);
    } catch (e) {
      if (mounted)
        setState(() => _error = 'Не удалось открыть выбор папки: $e');
    }
  }

  Future<void> _scan(String path) async {
    setState(() {
      _busy = true;
      _error = null;
      _preview = null;
    });
    try {
      final controller = AppScope.read(context);
      final service = BulkImportService(
        repo: controller.repo,
        archive: controller.archiveRepo,
      );
      await Future<void>.delayed(Duration.zero);
      final preview = await service.scanDirectoryAsync(Directory(path));
      if (mounted) setState(() => _preview = preview);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Папка недоступна или пуста: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    final preview = _preview;
    if (preview == null || preview.fileCount == 0) return;
    final controller = AppScope.read(context);
    if (controller.busy) return;
    final control = BulkImportControl();
    setState(() {
      _busy = true;
      _control = control;
      _error = null;
      _state = BulkImportState(
        status: BulkImportStatus.importing,
        totalFiles: preview.fileCount,
        totalBytes: preview.totalBytes,
        message: 'Подготовка импорта…',
      );
    });
    try {
      final result = await controller.importFolderToArchive(
        Directory(preview.rootPath),
        options: BulkImportOptions(
          preserveStructure: _preserveStructure,
          autoSort: _autoSort,
          queueOcr: _queueOcr,
          toArchive: _toArchive,
          workspaceId: widget.workspaceId,
          rootFolderId: widget.rootFolderId,
        ),
        control: control,
        onProgress: (s) {
          if (mounted) setState(() => _state = s);
        },
      );
      if (!mounted) return;
      setState(() {
        _state = result;
        _busy = false;
      });
      if (result != null) {
        showSnack(
          context,
          'Импорт: добавлено ${result.importedFiles}, дубликатов ${result.duplicateFiles}, ошибок ${result.failedFiles}, папок ${result.createdFolders}.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Ошибка импорта: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = _preview;
    final state = _state;
    final running = state != null && state.isRunning;
    final terminal = state != null && state.isTerminal;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.drive_folder_upload_outlined),
          SizedBox(width: 8),
          Expanded(child: Text('Массовый импорт папки в Архив')),
        ],
      ),
      content: SizedBox(
        width: 600,
        height: 480,
        child: ListView(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _pathCtrl,
                    enabled: !running,
                    decoration: const InputDecoration(
                      labelText: 'Папка-источник',
                      hintText: r'C:\Documents\Архив',
                      prefixIcon: Icon(Icons.folder_open_rounded, size: 18),
                    ),
                    onSubmitted: (v) {
                      if (v.trim().isNotEmpty) _scan(v.trim());
                    },
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: running || _busy ? null : _pickFolder,
                  icon: const Icon(Icons.folder_rounded, size: 17),
                  label: const Text('Выбрать…'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilterChip(
                  label: const Text('Сохранить структуру подпапок'),
                  selected: _preserveStructure,
                  onSelected: running
                      ? null
                      : (v) => setState(() => _preserveStructure = v),
                ),
                FilterChip(
                  label: const Text('Разложить через AutoRouter'),
                  selected: _autoSort,
                  onSelected: running
                      ? null
                      : (v) => setState(() => _autoSort = v),
                ),
                FilterChip(
                  label: const Text('В очередь OCR'),
                  selected: _queueOcr,
                  onSelected: running
                      ? null
                      : (v) => setState(() => _queueOcr = v),
                ),
                FilterChip(
                  label: const Text('Сразу в Архив'),
                  selected: _toArchive,
                  onSelected: running
                      ? null
                      : (v) => setState(() => _toArchive = v),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_busy && !running)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(),
              ),
            if (preview != null && !running && state == null) ...[
              Text(
                'Найдено файлов: ${preview.fileCount} · объём ${_formatBytes(preview.totalBytes)} · подпапок ${preview.folders.length}${preview.skippedUnsupported > 0 ? ' · пропущено неподдерживаемых ${preview.skippedUnsupported}' : ''}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (preview.folders.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final f in preview.folders.take(12))
                      Chip(
                        label: Text(
                          f,
                          style: theme.textTheme.labelSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (preview.folders.length > 12)
                      Chip(
                        label: Text('+${preview.folders.length - 12}'),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
            ],
            if (running) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: state.fraction),
              const SizedBox(height: 6),
              Text(
                '${state.message}${state.currentRelativePath.isNotEmpty ? ' · ${state.currentRelativePath}' : ''}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (terminal) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color:
                      (state.status == BulkImportStatus.cancelled
                              ? theme.colorScheme.errorContainer
                              : theme.colorScheme.primaryContainer)
                          .withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Добавлено: ${state.importedFiles} · дубликатов: ${state.duplicateFiles} · ошибок: ${state.failedFiles} · создано папок: ${state.createdFolders}',
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        if (running && !(state.status == BulkImportStatus.paused)) ...[
          TextButton(
            onPressed: () {
              _control?.pause();
            },
            child: const Text('Пауза'),
          ),
        ] else if (running) ...[
          TextButton(
            onPressed: () {
              _control?.resume();
            },
            child: const Text('Продолжить'),
          ),
        ],
        if (running)
          TextButton(
            onPressed: () {
              _control?.cancel();
            },
            child: const Text('Отменить'),
          ),
        TextButton(
          onPressed: running ? null : () => Navigator.pop(context, _state),
          child: Text(terminal ? 'Закрыть' : 'Отмена'),
        ),
        FilledButton.icon(
          onPressed:
              running || _busy || preview == null || preview.fileCount == 0
              ? null
              : _start,
          icon: const Icon(Icons.play_arrow_rounded, size: 18),
          label: const Text('Импортировать'),
        ),
      ],
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes Б';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} КБ';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} ГБ';
  }
}
