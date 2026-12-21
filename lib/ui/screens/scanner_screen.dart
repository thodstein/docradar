import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../../app/scope.dart';
import '../../core/utils/dr_date.dart';
import '../../services/document_scanner_service.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

/// Built-in offline multi-page scanner: capture pages with the camera or pick
/// photos/files, apply the "Ч/Б документ" filter, rotate/remove pages and save
/// everything as one encrypted PDF in the Inbox (or into a specific card).
/// No plaintext files survive the flow — captures and the PDF scratch file
/// are deleted in `finally`.
class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key, this.attachToDocId});

  /// When set, the assembled PDF is attached to this document instead of
  /// being imported into the Inbox.
  final String? attachToDocId;

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  final DocumentScannerService _scanner = DocumentScannerService();
  final List<ScanPageResult> _pages = [];
  bool _blackWhite = true;
  bool _busy = false;
  bool _capturing = false;
  String? _message;
  bool _error = false;

  void _say(String text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _error = error;
    });
  }

  Future<void> _addPicked(List<XFile> picked, {bool deleteSource = false}) async {
    if (picked.isEmpty || !mounted) return;
    setState(() => _busy = true);
    var added = 0;
    try {
      for (final x in picked) {
        Uint8List? bytes;
        try {
          bytes = await x.readAsBytes();
        } catch (_) {
          bytes = null;
        } finally {
          if (deleteSource) {
            try {
              final f = File(x.path);
              if (f.existsSync()) await f.delete();
            } catch (_) {}
          }
        }
        if (bytes == null || bytes.isEmpty) continue;
        try {
          final page = await _scanner.processPage(bytes, blackWhite: _blackWhite);
          _pages.add(page);
          added++;
        } catch (_) {}
      }
      if (added == 0) {
        _say('Не удалось обработать выбранные изображения.', error: true);
      } else {
        _say('Добавлено страниц: $added. Всего: ${_pages.length}.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _capture() async {
    if (_capturing || _busy) return;
    setState(() => _capturing = true);
    try {
      final picker = ImagePicker();
      final x = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 95,
        maxWidth: 3000,
        preferredCameraDevice: CameraDevice.rear,
      );
      if (x != null) await _addPicked([x], deleteSource: true);
    } catch (e) {
      _say('Камера недоступна на этом устройстве. Используйте «Галерею» или «Файлы»: $e', error: true);
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _pickGallery() async {
    if (_busy) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickMultiImage(imageQuality: 95, maxWidth: 3000);
      await _addPicked(picked, deleteSource: true);
    } catch (e) {
      _say('Не удалось открыть галерею: $e', error: true);
    }
  }

  Future<void> _pickFiles() async {
    if (_busy) return;
    PickedFiles? picked;
    try {
      picked = await pickFilesInteractive(dialogTitle: 'Выберите фото или сканы страниц');
      if (picked.files.isEmpty) return;
      await _addPicked([for (final f in picked.files) XFile(f.path)]);
    } catch (e) {
      _say('Не удалось открыть файлы: $e', error: true);
    } finally {
      await picked?.disposeTemporary();
    }
  }

  Future<void> _rotate(int index) async {
    if (_busy || index < 0 || index >= _pages.length) return;
    setState(() => _busy = true);
    try {
      final rotated = await _scanner.rotatePage(_pages[index].bytes);
      if (mounted) setState(() => _pages[index] = rotated);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _remove(int index) {
    if (_busy || index < 0 || index >= _pages.length) return;
    setState(() {
      _pages.removeAt(index);
      _message = _pages.isEmpty ? null : 'Страница удалена. Осталось: ${_pages.length}.';
      _error = false;
    });
  }

  void _clear() {
    if (_busy) return;
    setState(() {
      _pages.clear();
      _message = null;
      _error = false;
    });
  }

  Future<void> _reprocessAll() async {
    if (_busy || _pages.isEmpty) return;
    setState(() => _busy = true);
    try {
      final processed = <ScanPageResult>[];
      for (final page in _pages) {
        processed.add(await _scanner.processPage(page.bytes, blackWhite: _blackWhite));
      }
      if (mounted) setState(() => _pages
        ..clear()
        ..addAll(processed));
      _say('Фильтр «${_blackWhite ? 'Ч/Б документ' : 'Цветной документ'}» применён заново.');
    } catch (e) {
      _say('Не удалось обработать страницы: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy || _pages.isEmpty) return;
    final controller = AppScope.read(context);
    final docId = widget.attachToDocId;
    setState(() {
      _busy = true;
      _message = null;
    });
    File? tmp;
    try {
      final pdf = await _scanner.buildPdf([for (final p in _pages) p.bytes]);
      final tmpDir = Directory(p.join(controller.vaultDir.path, 'tmp'));
      if (!tmpDir.existsSync()) tmpDir.createSync(recursive: true);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      tmp = File(p.join(tmpDir.path, 'scan_$stamp.pdf'));
      await tmp.writeAsBytes(pdf, flush: true);
      if (docId != null && docId.isNotEmpty) {
        final results = await controller.addAttachmentsToDocument(docId, [tmp]);
        if (!mounted) return;
        if (results.isNotEmpty && results.first.status == 'duplicate') {
          _say(results.first.message, error: true);
          return;
        }
        if (results.isNotEmpty && results.first.status == 'failed') {
          _say(results.first.message, error: true);
          return;
        }
        _pages.clear();
        showSnack(context, 'Скан сохранён в документ (${results.length} файл, OCR запущен).');
        context.go('/doc/$docId');
      } else {
        final results = await controller.importFiles([tmp], toInbox: true);
        if (!mounted) return;
        final first = results.isEmpty ? null : results.first;
        if (first == null || first.status == 'failed') {
          _say(first?.message ?? 'Не удалось импортировать скан.', error: true);
          return;
        }
        _pages.clear();
        showSnack(context, first.status == 'duplicate' ? first.message : 'Скан сохранён во «Входящие» и отправлен на OCR.');
        context.go('/inbox');
      }
    } catch (e) {
      _say('Не удалось собрать PDF: $e', error: true);
    } finally {
      if (tmp != null) {
        try {
          if (tmp.existsSync()) await tmp.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final attach = widget.attachToDocId;
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final pad = wide ? 28.0 : 16.0;
      return ListView(
        padding: EdgeInsets.fromLTRB(pad, pad, pad, 110),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeader(
                    title: 'Сканер документов',
                    subtitle: attach == null
                        ? 'Многостраничный захват: камера, галерея или файлы → фильтр «Ч/Б документ» → один PDF во «Входящие» с автоматическим OCR'
                        : 'Сканирование в документ: страницы будут собраны в один PDF и прикреплены к текущей карточке',
                    actions: [
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickFiles,
                        icon: const Icon(Icons.folder_open_outlined, size: 18),
                        label: const Text('Файлы'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickGallery,
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('Галерея'),
                      ),
                      FilledButton.icon(
                        onPressed: _busy ? null : _capture,
                        icon: _capturing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.camera_alt_rounded, size: 18),
                        label: Text(_pages.isEmpty ? 'Снять страницу' : 'Снять ещё (${_pages.length})'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_message != null) ...[
                    _Banner(text: _message!, error: _error),
                    const SizedBox(height: 12),
                  ],
                  SectionCard(
                    title: 'Параметры сканирования',
                    icon: Icons.tune_rounded,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _blackWhite,
                          onChanged: _busy
                              ? null
                              : (v) {
                                  setState(() => _blackWhite = v);
                                  // Re-read hint for the next pages; existing pages can be reprocessed.
                                },
                          title: const Text('Ч/Б документ'),
                          subtitle: const Text('Высококонтрастный чёрно-белый фильтр для текста; выключите для цветных документов и фото'),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _pages.isEmpty
                                    ? 'Добавьте первую страницу: снимите камерой или выберите готовые сканы.'
                                    : 'Страниц: ${_pages.length}. Порядок можно менять кнопками ←/→, поворот — по 90°.',
                                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                              ),
                            ),
                            if (_pages.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: _busy ? null : _reprocessAll,
                                icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                                label: const Text('Применить фильтр'),
                              ),
                              const SizedBox(width: 8),
                              TextButton.icon(
                                onPressed: _busy ? null : _clear,
                                icon: const Icon(Icons.clear_all_rounded, size: 17),
                                label: const Text('Очистить'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_busy && _pages.isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: LinearProgressIndicator(minHeight: 3),
                    ),
                  if (_pages.isEmpty)
                    const SectionCard(
                      title: 'Страницы скана',
                      icon: Icons.pages_outlined,
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: EmptyState(
                          icon: Icons.document_scanner_outlined,
                          title: 'Пока нет страниц',
                          message: 'Снимите страницу камерой или добавьте фото/сканы из галереи либо файлов. Каждая страница обрабатывается в фоновом изоляте и остаётся зашифрованной после сохранения.',
                        ),
                      ),
                    )
                  else
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: wide ? 320 : 240,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.72,
                      ),
                      itemCount: _pages.length,
                      itemBuilder: (context, i) => _ScanPageCard(
                        page: _pages[i],
                        index: i,
                        total: _pages.length,
                        busy: _busy,
                        onRotate: () => _rotate(i),
                        onLeft: i == 0 ? null : () => setState(() => _pages.insert(i - 1, _pages.removeAt(i))),
                        onRight: i == _pages.length - 1 ? null : () => setState(() => _pages.insert(i + 1, _pages.removeAt(i))),
                        onDelete: () => _remove(i),
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _busy || _pages.isEmpty ? null : _save,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.picture_as_pdf_rounded),
                    label: Text(
                      _pages.isEmpty
                          ? 'Добавьте страницы для сохранения PDF'
                          : attach == null
                              ? 'Сохранить PDF во «Входящие» (${_pages.length} ${pluralRu(_pages.length, 'страница', 'страницы', 'страниц')})'
                              : 'Прикрепить PDF к документу (${_pages.length} ${pluralRu(_pages.length, 'страница', 'страницы', 'страниц')})',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.error});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: (error ? theme.colorScheme.errorContainer : theme.colorScheme.primaryContainer).withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(error ? Icons.error_outline_rounded : Icons.info_outline_rounded, size: 19),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}

class _ScanPageCard extends StatelessWidget {
  const _ScanPageCard({
    required this.page,
    required this.index,
    required this.total,
    required this.busy,
    required this.onRotate,
    required this.onDelete,
    this.onLeft,
    this.onRight,
  });

  final ScanPageResult page;
  final int index;
  final int total;
  final bool busy;
  final VoidCallback onRotate;
  final VoidCallback onDelete;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Expanded(
            child: Container(
              color: Colors.white,
              width: double.infinity,
              padding: const EdgeInsets.all(6),
              child: Image.memory(page.bytes, fit: BoxFit.contain, gaplessPlayback: true),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
            child: Row(
              children: [
                Text('Стр. ${index + 1} из $total', style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                const Spacer(),
                IconButton(tooltip: 'Левее', visualDensity: VisualDensity.compact, onPressed: busy ? null : onLeft, icon: const Icon(Icons.arrow_back_rounded, size: 17)),
                IconButton(tooltip: 'Повернуть на 90°', visualDensity: VisualDensity.compact, onPressed: busy ? null : onRotate, icon: const Icon(Icons.rotate_right_rounded, size: 18)),
                IconButton(tooltip: 'Правее', visualDensity: VisualDensity.compact, onPressed: busy ? null : onRight, icon: const Icon(Icons.arrow_forward_rounded, size: 17)),
                IconButton(tooltip: 'Удалить страницу', visualDensity: VisualDensity.compact, onPressed: busy ? null : onDelete, icon: Icon(Icons.delete_outline_rounded, size: 18, color: theme.colorScheme.error)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
