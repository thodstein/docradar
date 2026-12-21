import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/database/app_database.dart';
import '../../core/ocr/ocr_field_parser.dart';
import '../../core/pdf/bundle_models.dart';
import '../../core/pdf/pdf_page_editor.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../../services/export_service.dart';
import '../../services/ocr_service.dart';
import '../../services/pdf_render_service.dart';
import 'common.dart';
import 'pickers.dart';

/// Files tab of the document screen: attachment list, encrypted inline viewer,
/// OCR text & suggestions, Safe Redaction editor and page mini-editor.
class DocumentFilesTab extends StatefulWidget {
  const DocumentFilesTab({
    super.key,
    required this.view,
    this.initialAttachmentId,
    required this.redactions,
    required this.onRedactionsChanged,
  });

  final DocumentView view;
  final String? initialAttachmentId;
  final Map<String, Map<int, List<NormalizedRect>>> redactions;
  final void Function(String attachmentId, Map<int, List<NormalizedRect>> zones) onRedactionsChanged;

  @override
  State<DocumentFilesTab> createState() => _DocumentFilesTabState();
}

class _DocumentFilesTabState extends State<DocumentFilesTab> {
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.initialAttachmentId ?? (widget.view.attachments.isEmpty ? null : widget.view.attachments.first.id);
  }

  @override
  void didUpdateWidget(covariant DocumentFilesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final atts = widget.view.attachments;
    if (_selectedId == null || !atts.any((a) => a.id == _selectedId)) {
      _selectedId = widget.initialAttachmentId != null && atts.any((a) => a.id == widget.initialAttachmentId)
          ? widget.initialAttachmentId
          : (atts.isEmpty ? null : atts.first.id);
    }
  }

  Future<void> _addFiles() async {
    final controller = AppScope.read(context);
    if (controller.importing) return;
    PickedFiles? picked;
    try {
      picked = await pickFilesInteractive(dialogTitle: 'Добавить файлы в документ');
      if (picked.files.isEmpty) return;
      final results = await controller.addAttachmentsToDocument(widget.view.id, picked.files);
      if (!mounted) return;
      final imported = results.where((r) => r.status == 'imported').length;
      final dup = results.where((r) => r.status == 'duplicate').length;
      final failed = results.where((r) => r.status == 'failed').length;
      final parts = [if (imported > 0) 'добавлено: $imported', if (dup > 0) 'дубликатов: $dup', if (failed > 0) 'ошибок: $failed'];
      showSnack(context, parts.isEmpty ? 'Файлы обработаны.' : 'Готово · ${parts.join(' · ')}', error: failed > 0 && imported == 0);
      final updated = controller.viewById(widget.view.id);
      if (updated != null && updated.attachments.isNotEmpty) {
        setState(() => _selectedId = updated.attachments.last.id);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Не удалось добавить файлы: $e', error: true);
    } finally {
      await picked?.disposeTemporary();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final atts = widget.view.attachments;
    final selected = atts.where((a) => a.id == _selectedId).firstOrNull;

    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(child: Text('Вложения · ${atts.length}', style: theme.textTheme.titleMedium)),
          FilledButton.tonalIcon(
            onPressed: controller.importing ? null : _addFiles,
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Добавить'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12), visualDensity: VisualDensity.compact),
          ),
        ]),
        const SizedBox(height: 10),
        if (atts.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14), border: Border.all(color: theme.colorScheme.outlineVariant)),
            child: Column(children: [
              Icon(Icons.attach_file_rounded, size: 28, color: theme.colorScheme.primary),
              const SizedBox(height: 8),
              Text('Вложений пока нет', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text('Добавьте PDF или сканы — они будут зашифрованы и распознаны офлайн.', textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              OutlinedButton.icon(onPressed: controller.importing ? null : _addFiles, icon: const Icon(Icons.upload_file_rounded, size: 17), label: const Text('Выбрать файлы')),
            ]),
          )
        else
          for (final att in atts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _AttachmentTile(
                attachment: att,
                selected: att.id == _selectedId,
                zonesCount: widget.redactions[att.id]?.values.fold<int>(0, (s, l) => s + l.length) ?? 0,
                onTap: () => setState(() => _selectedId = att.id),
              ),
            ),
        if (atts.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Файлы хранятся в зашифрованном виде (AES-256-GCM, блоки 64 КиБ). Расшифровка выполняется только в памяти или во временной папке, которая очищается автоматически.', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4)),
        ],
      ],
    );

    final preview = selected == null
        ? const Card(
            child: SizedBox(
              height: 340,
              child: EmptyState(icon: Icons.preview_outlined, title: 'Выберите вложение', message: 'Здесь появится просмотр файла, текст OCR и инструменты безопасного вычёркивания.'),
            ),
          )
        : _AttachmentViewer(
            key: ValueKey('${selected.id}_${selected.hlcUpdatedAt}'),
            attachment: selected,
            zones: widget.redactions[selected.id] ?? const {},
            onZonesChanged: (z) => widget.onRedactionsChanged(selected.id, z),
            onRemoved: () {
              final c = AppScope.read(context);
              final current = c.viewById(widget.view.id);
              setState(() => _selectedId = current != null && current.attachments.isNotEmpty ? current.attachments.first.id : null);
            },
            onOcrUpdated: () => AppScope.read(context).refresh(),
          );

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 960;
      if (wide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 300, child: list),
            const SizedBox(width: 16),
            Expanded(child: preview),
          ],
        );
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [list, const SizedBox(height: 16), preview]);
    });
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({required this.attachment, required this.selected, required this.zonesCount, required this.onTap});
  final Attachment attachment;
  final bool selected;
  final int zonesCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = attachment;
    final isPdf = PdfRenderService.isPdfMime(a.mimeType, a.originalFilename);
    final ocr = switch (a.ocrStatus) {
      'done' => ('OCR готов', DocRadarColors.trafficOk),
      'low_quality' => ('Низкое качество', DocRadarColors.trafficWarning),
      'empty' => ('Текст не найден', DocRadarColors.trafficWarning),
      'unavailable' => ('OCR недоступен', DocRadarColors.trafficWarning),
      'failed' => ('Ошибка OCR', DocRadarColors.trafficOverdue),
      _ => ('Ожидает OCR', DocRadarColors.trafficNeutral),
    };
    return Material(
      color: selected ? theme.colorScheme.primary.withValues(alpha: 0.1) : theme.colorScheme.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: selected ? theme.colorScheme.primary : theme.colorScheme.outlineVariant.withValues(alpha: 0.7))),
          child: Row(children: [
            SoftIcon(icon: isPdf ? Icons.picture_as_pdf_rounded : Icons.image_rounded, color: isPdf ? DocRadarColors.trafficOverdue : DocRadarColors.trafficInProgress, size: 38),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.originalFilename, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontSize: 13.5, height: 1.2)),
                const SizedBox(height: 3),
                Text('${ExportService.roleLabel(a.role)} · ${formatBytes(a.sizeBytes)} · ${a.pageCount} с.', maxLines: 2, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.25)),
                const SizedBox(height: 4),
                Wrap(spacing: 5, runSpacing: 3, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: ocr.$2.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                    child: Text(a.ocrQualityScore != null && a.ocrStatus == 'done' ? '${ocr.$1} · ${a.ocrQualityScore}%' : ocr.$1, style: theme.textTheme.labelSmall?.copyWith(color: ocr.$2, fontWeight: FontWeight.w700, fontSize: 10.5)),
                  ),
                  if (zonesCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                      child: Text('Вычёркиваний: $zonesCount', style: theme.textTheme.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 10.5)),
                    ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _AttachmentViewer extends StatefulWidget {
  const _AttachmentViewer({
    super.key,
    required this.attachment,
    required this.zones,
    required this.onZonesChanged,
    required this.onRemoved,
    required this.onOcrUpdated,
  });

  final Attachment attachment;
  final Map<int, List<NormalizedRect>> zones;
  final ValueChanged<Map<int, List<NormalizedRect>>> onZonesChanged;
  final VoidCallback onRemoved;
  final VoidCallback onOcrUpdated;

  @override
  State<_AttachmentViewer> createState() => _AttachmentViewerState();
}

class _AttachmentViewerState extends State<_AttachmentViewer> {
  Uint8List? _bytes;
  String? _error;
  bool _loading = true;
  String _ocrText = '';
  OcrSuggestions? _suggestions;
  bool _showOcr = false;
  bool _ocrBusy = false;
  String? _ocrMessage;
  final _pdfController = PdfViewerController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final controller = AppScope.read(context);
    final att = widget.attachment;
    try {
      final bytes = await controller.repo.blobs.decryptBytes(att.blobUuid, controller.repo.dek, expectedSha256: att.sha256Hash);
      final text = await controller.ocrTextForAttachment(att);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _ocrText = text;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  Future<void> _downloadOriginal() async {
    final bytes = _bytes;
    if (bytes == null) return;
    final ok = await saveBytesInteractive(fileName: widget.attachment.originalFilename, bytes: bytes, mimeType: widget.attachment.mimeType, dialogTitle: 'Сохранить оригинал файла');
    if (mounted) showSnack(context, ok ? 'Файл сохранён (без шифрования — храните осторожно).' : 'Сохранение отменено.', error: false);
  }

  Future<void> _runOcr() async {
    final controller = AppScope.read(context);
    setState(() {
      _ocrBusy = true;
      _ocrMessage = null;
    });
    try {
      final job = await controller.runOcrForAttachment(widget.attachment.id);
      if (!mounted) return;
      if (job == null) {
        setState(() => _ocrMessage = controller.errorMessage ?? 'Не удалось выполнить распознавание.');
      } else {
        final o = job.outcome;
        setState(() {
          _ocrText = o.text;
          _suggestions = job.suggestions;
          _showOcr = true;
          _ocrMessage = switch (o.status) {
            OcrStatus.done => o.usedTextLayer ? 'Текст извлечён из PDF · качество ${o.qualityScore}%' : 'Распознано офлайн · качество ${o.qualityScore}%${o.qualityReason != null ? ' · ${o.qualityReason}' : ''}',
            OcrStatus.lowQuality => 'Низкое качество: ${o.qualityReason ?? o.qualityScore}%. Проверьте поля вручную.',
            OcrStatus.empty => 'Текст на изображении не обнаружен.',
            OcrStatus.engineUnavailable => o.engineMessage ?? 'Движок OCR недоступен.',
            OcrStatus.failed => o.engineMessage ?? 'Ошибка распознавания.',
          };
        });
        widget.onOcrUpdated();
      }
    } catch (e) {
      if (mounted) setState(() => _ocrMessage = 'Ошибка OCR: $e');
    } finally {
      if (mounted) setState(() => _ocrBusy = false);
    }
  }

  Future<void> _applySuggestions() async {
    final s = _suggestions;
    if (s == null) return;
    final controller = AppScope.read(context);
    await controller.applyOcrSuggestions(widget.attachment.documentId, s);
    if (!mounted) return;
    setState(() => _suggestions = null);
    showSnack(context, 'Подсказки OCR применены к пустым полям карточки.');
  }

  Future<void> _changeRole(String role) async {
    final controller = AppScope.read(context);
    await controller.repo.setAttachmentRole(widget.attachment.id, role);
    await controller.refresh();
  }

  Future<void> _remove() async {
    final ok = await confirmAction(context, title: 'Удалить вложение?', message: 'Файл «${widget.attachment.originalFilename}» будет удалён из документа. Если он больше нигде не используется, зашифрованный файл также удаляется.', confirmLabel: 'Удалить', destructive: true);
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    await controller.repo.removeAttachment(widget.attachment.id);
    await controller.refresh();
    widget.onRemoved();
  }

  Future<void> _openRedaction() async {
    final controller = AppScope.read(context);
    final result = await showDialog<Map<int, List<NormalizedRect>>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RedactionDialog(attachment: widget.attachment, initialZones: widget.zones, exportService: controller.exportService!),
    );
    if (result != null && mounted) {
      widget.onZonesChanged(result);
      final total = result.values.fold<int>(0, (s, l) => s + l.length);
      showSnack(context, total == 0 ? 'Зоны вычёркивания очищены.' : 'Зон безопасного вычёркивания: $total. Они будут применены при экспорте PDF-пакета.');
    }
  }

  Future<void> _openPageEditor() async {
    final controller = AppScope.read(context);
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PageEditorDialog(attachment: widget.attachment, view: widget.attachment.documentId, exportService: controller.exportService!),
    );
    if (changed == true && mounted) {
      showSnack(context, 'Новый PDF из отредактированных страниц добавлен во вложения.');
      widget.onOcrUpdated();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final att = widget.attachment;
    final isPdf = PdfRenderService.isPdfMime(att.mimeType, att.originalFilename);
    final isImage = PdfRenderService.isImageMime(att.mimeType, att.originalFilename);
    final bytes = _bytes;
    final zonesTotal = widget.zones.values.fold<int>(0, (s, l) => s + l.length);

    Widget viewer;
    if (_loading) {
      viewer = const SizedBox(height: 420, child: Center(child: CircularProgressIndicator()));
    } else if (_error != null) {
      viewer = SizedBox(
        height: 300,
        child: EmptyState(icon: Icons.lock_outline_rounded, title: 'Не удалось расшифровать файл', message: _error!),
      );
    } else if (bytes == null) {
      viewer = const SizedBox(height: 200, child: Center(child: Text('Нет данных')));
    } else if (isPdf) {
      viewer = Container(
        height: 560,
        decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14), border: Border.all(color: theme.colorScheme.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: PdfViewer.data(
          bytes,
          sourceName: '${att.id}_${att.sha256Hash.substring(0, math.min(8, att.sha256Hash.length))}',
          controller: _pdfController,
          params: PdfViewerParams(backgroundColor: theme.colorScheme.surfaceContainerHigh, margin: 10, maxScale: 6),
        ),
      );
    } else if (isImage) {
      viewer = Container(
        height: 480,
        decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14), border: Border.all(color: theme.colorScheme.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 7,
          boundaryMargin: const EdgeInsets.all(60),
          child: Center(child: Padding(padding: const EdgeInsets.all(8), child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true))),
        ),
      );
    } else {
      viewer = Container(
        height: 220,
        decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14), border: Border.all(color: theme.colorScheme.outlineVariant)),
        child: EmptyState(icon: Icons.insert_drive_file_outlined, title: 'Предпросмотр недоступен', message: 'Формат ${att.mimeType} нельзя показать на устройстве. Файл сохранён в зашифрованном виде — его можно скачать.'),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(att.originalFilename, style: theme.textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text('${formatBytes(att.sizeBytes)} · ${att.pageCount} ${pluralRu(att.pageCount, 'страница', 'страницы', 'страниц')} · SHA-256 ${att.sha256Hash.substring(0, math.min(12, att.sha256Hash.length))}…', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ]),
              ),
              PopupMenuButton<String>(
                tooltip: 'Роль вложения',
                onSelected: _changeRole,
                itemBuilder: (ctx) => [
                  for (final e in ExportService.attachmentRoleLabels.entries)
                    PopupMenuItem(
                      value: e.key,
                      child: Row(children: [
                        Icon(e.key == att.role ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, size: 16),
                        const SizedBox(width: 8),
                        Text(e.value),
                      ]),
                    ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: theme.colorScheme.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(ExportService.roleLabel(att.role), style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 4),
                    Icon(Icons.expand_more_rounded, size: 16, color: theme.colorScheme.primary),
                  ]),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(onPressed: bytes == null ? null : _downloadOriginal, icon: const Icon(Icons.download_rounded, size: 17), label: const Text('Скачать оригинал')),
              OutlinedButton.icon(
                onPressed: _ocrBusy ? null : _runOcr,
                icon: _ocrBusy ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.document_scanner_outlined, size: 17),
                label: Text(_ocrBusy ? 'Распознавание…' : (att.ocrStatus == 'pending' ? 'Распознать текст' : 'Распознать заново')),
              ),
              if (_ocrText.isNotEmpty || att.ocrStatus != 'pending')
                OutlinedButton.icon(
                  onPressed: () => setState(() => _showOcr = !_showOcr),
                  icon: Icon(_showOcr ? Icons.text_fields_rounded : Icons.subject_rounded, size: 17),
                  label: Text(_showOcr ? 'Скрыть текст OCR' : 'Текст OCR'),
                ),
              if (isPdf || isImage) ...[
                OutlinedButton.icon(
                  onPressed: _loading || bytes == null ? null : _openRedaction,
                  icon: const Icon(Icons.visibility_off_rounded, size: 17),
                  label: Text(zonesTotal > 0 ? 'Вычёркивание ($zonesTotal)' : 'Безопасное вычёркивание'),
                  style: OutlinedButton.styleFrom(foregroundColor: zonesTotal > 0 ? DocRadarColors.trafficOverdue : null),
                ),
                OutlinedButton.icon(onPressed: _loading || bytes == null ? null : _openPageEditor, icon: const Icon(Icons.auto_fix_high_rounded, size: 17), label: const Text('Редактор страниц')),
              ],
              IconButton(tooltip: 'Удалить вложение', onPressed: _remove, icon: Icon(Icons.delete_outline_rounded, color: theme.colorScheme.error)),
            ]),
            if (_ocrMessage != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_ocrMessage!, style: theme.textTheme.bodySmall)),
                ]),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        viewer,
        if (_showOcr) ...[
          const SizedBox(height: 12),
          SectionCard(
            title: 'Распознанный текст',
            subtitle: att.ocrQualityScore != null ? 'Качество ${att.ocrQualityScore}% · статус «${_ocrStatusRu(att.ocrStatus)}»' : 'Текст хранится в базе в сжатом виде и участвует в полнотекстовом поиске',
            icon: Icons.text_snippet_outlined,
            child: _ocrText.trim().isEmpty
                ? Text('Текст ещё не распознан. Нажмите «Распознать текст» или заполните поля карточки вручную.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: SingleChildScrollView(
                      child: SelectableText(_ocrText.trim(), style: theme.textTheme.bodySmall?.copyWith(height: 1.5, fontFamily: 'DocRadarMono', fontSize: 12.5)),
                    ),
                  ),
          ),
        ],
        if (_suggestions != null && _suggestions!.chips.isNotEmpty) ...[
          const SizedBox(height: 12),
          SectionCard(
            title: 'Подсказки по реквизитам',
            subtitle: 'Будут заполнены только пустые поля карточки',
            icon: Icons.auto_awesome_rounded,
            trailing: FilledButton.tonalIcon(
              onPressed: _applySuggestions,
              icon: const Icon(Icons.done_rounded, size: 16),
              label: const Text('Применить'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12), visualDensity: VisualDensity.compact),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in _suggestions!.chips)
                  Chip(avatar: Icon(c.isDate ? Icons.event_rounded : Icons.label_important_outline_rounded, size: 15), label: Text('${c.label}: ${c.displayValue ?? c.value}')),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static String _ocrStatusRu(String status) => switch (status) {
        'done' => 'распознано',
        'low_quality' => 'низкое качество',
        'empty' => 'текст не найден',
        'unavailable' => 'движок недоступен',
        'failed' => 'ошибка',
        _ => 'ожидает',
      };
}

// -----------------------------------------------------------------------------
// Safe Redaction dialog
// -----------------------------------------------------------------------------

class _RedactionDialog extends StatefulWidget {
  const _RedactionDialog({required this.attachment, required this.initialZones, required this.exportService});
  final Attachment attachment;
  final Map<int, List<NormalizedRect>> initialZones;
  final ExportService exportService;

  @override
  State<_RedactionDialog> createState() => _RedactionDialogState();
}

class _RedactionDialogState extends State<_RedactionDialog> {
  List<RasterPage>? _pages;
  String? _error;
  int _pageIndex = 0;
  late Map<int, List<NormalizedRect>> _zones;
  Offset? _dragStart;
  Rect? _draftRect;
  Rect? _imageRect;

  @override
  void initState() {
    super.initState();
    _zones = {for (final e in widget.initialZones.entries) e.key: [...e.value]};
    _load();
  }

  Future<void> _load() async {
    try {
      final pages = await widget.exportService.pagesForEditing(widget.attachment, dpi: 110);
      if (!mounted) return;
      setState(() => _pages = pages);
    } catch (e) {
      if (mounted) setState(() => _error = 'Не удалось подготовить страницы: $e');
    }
  }

  List<NormalizedRect> get _currentZones => _zones[_pageIndex] ?? const [];

  void _setZones(List<NormalizedRect> list) {
    setState(() {
      if (list.isEmpty) {
        _zones.remove(_pageIndex);
      } else {
        _zones[_pageIndex] = list;
      }
    });
  }

  NormalizedRect? _toNormalized(Rect r) {
    final img = _imageRect;
    if (img == null || img.width <= 0 || img.height <= 0) return null;
    final l = ((r.left - img.left) / img.width).clamp(0.0, 1.0);
    final t = ((r.top - img.top) / img.height).clamp(0.0, 1.0);
    final rr = ((r.right - img.left) / img.width).clamp(0.0, 1.0);
    final bb = ((r.bottom - img.top) / img.height).clamp(0.0, 1.0);
    if (rr - l < 0.01 || bb - t < 0.01) return null;
    return NormalizedRect(left: l, top: t, width: rr - l, height: bb - t);
  }

  Rect _zoneRect(NormalizedRect z, Rect img) => Rect.fromLTWH(img.left + z.left * img.width, img.top + z.top * img.height, z.width * img.width, z.height * img.height);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pages = _pages;
    final totalZones = _zones.values.fold<int>(0, (s, l) => s + l.length);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980, maxHeight: 860),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 10, 10),
              child: Row(children: [
                const SoftIcon(icon: Icons.visibility_off_rounded, color: DocRadarColors.trafficOverdue, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Безопасное вычёркивание', style: theme.textTheme.titleLarge),
                    Text('${widget.attachment.originalFilename} · проведите пальцем или мышью по области, которую нужно скрыть', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ]),
                ),
                IconButton(tooltip: 'Закрыть', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
              ]),
            ),
            const Divider(),
            Expanded(
              child: _error != null
                  ? EmptyState(icon: Icons.error_outline_rounded, title: 'Ошибка подготовки страниц', message: _error!)
                  : pages == null
                      ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 12), Text('Рендер страниц во временную папку…')]))
                      : Column(children: [
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                              decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(14)),
                              clipBehavior: Clip.antiAlias,
                              child: LayoutBuilder(builder: (context, constraints) {
                                final page = pages[_pageIndex];
                                final iw = page.width.toDouble();
                                final ih = page.height.toDouble();
                                final boxW = constraints.maxWidth;
                                final boxH = constraints.maxHeight;
                                final scale = math.min(boxW / iw, boxH / ih);
                                final dw = iw * scale;
                                final dh = ih * scale;
                                final imgRect = Rect.fromLTWH((boxW - dw) / 2, (boxH - dh) / 2, dw, dh);
                                _imageRect = imgRect;
                                final zones = _currentZones;
                                return GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanStart: (d) => setState(() {
                                    _dragStart = d.localPosition;
                                    _draftRect = Rect.fromPoints(d.localPosition, d.localPosition);
                                  }),
                                  onPanUpdate: (d) => setState(() {
                                    if (_dragStart != null) _draftRect = Rect.fromPoints(_dragStart!, d.localPosition);
                                  }),
                                  onPanEnd: (_) {
                                    final draft = _draftRect;
                                    final normalized = draft == null ? null : _toNormalized(draft);
                                    setState(() {
                                      _dragStart = null;
                                      _draftRect = null;
                                      if (normalized != null) {
                                        _zones[_pageIndex] = [..._currentZones, normalized];
                                      }
                                    });
                                  },
                                  child: Stack(children: [
                                    Positioned.fromRect(
                                      rect: imgRect,
                                      child: IgnorePointer(child: Image.memory(page.imageBytes, fit: BoxFit.fill, gaplessPlayback: true)),
                                    ),
                                    for (final z in zones)
                                      Positioned.fromRect(
                                        rect: _zoneRect(z, imgRect),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.72),
                                            border: Border.all(color: const Color(0xFFFF5252), width: 2),
                                            borderRadius: BorderRadius.circular(2),
                                          ),
                                        ),
                                      ),
                                    if (_draftRect != null)
                                      Positioned.fromRect(
                                        rect: _draftRect!,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.45),
                                            border: Border.all(color: const Color(0xFFFFD54F), width: 2),
                                          ),
                                        ),
                                      ),
                                  ]),
                                );
                              }),
                            ),
                          ),
                          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            IconButton.outlined(tooltip: 'Предыдущая страница', onPressed: _pageIndex > 0 ? () => setState(() { _pageIndex--; _draftRect = null; _dragStart = null; }) : null, icon: const Icon(Icons.chevron_left_rounded)),
                            Text('Страница ${_pageIndex + 1} из ${pages.length}', style: theme.textTheme.titleSmall),
                            IconButton.outlined(tooltip: 'Следующая страница', onPressed: _pageIndex < pages.length - 1 ? () => setState(() { _pageIndex++; _draftRect = null; _dragStart = null; }) : null, icon: const Icon(Icons.chevron_right_rounded)),
                            OutlinedButton.icon(onPressed: _currentZones.isEmpty ? null : () => _setZones(_currentZones.sublist(0, _currentZones.length - 1)), icon: const Icon(Icons.undo_rounded, size: 17), label: const Text('Отменить')),
                            OutlinedButton.icon(onPressed: _currentZones.isEmpty ? null : () => _setZones(const []), icon: const Icon(Icons.layers_clear_rounded, size: 17), label: const Text('Очистить страницу')),
                          ]),
                          if (pages.length > 1 && pages.length <= 14) ...[
                            const SizedBox(height: 8),
                            Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
                              for (var i = 0; i < pages.length; i++)
                                ChoiceChip(
                                  label: Text('${i + 1}'),
                                  selected: i == _pageIndex,
                                  avatar: (_zones[i]?.isNotEmpty ?? false) ? const Icon(Icons.block_rounded, size: 13, color: Color(0xFFFF5252)) : null,
                                  onSelected: (_) => setState(() { _pageIndex = i; _draftRect = null; _dragStart = null; }),
                                ),
                            ]),
                          ],
                        ]),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Icon(Icons.verified_user_outlined, size: 16, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Зоны выжигаются в пикселях растра при сборке PDF-пакета: содержимое под ними не попадает в готовый файл. Всего зон: $totalZones.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35))),
                ]),
                const SizedBox(height: 12),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
                  const SizedBox(width: 8),
                  FilledButton.icon(onPressed: () => Navigator.of(context).pop(_zones), icon: const Icon(Icons.check_rounded, size: 18), label: const Text('Сохранить зоны')),
                ]),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Mini page editor: rotate / reorder / delete pages → new PDF attachment
// -----------------------------------------------------------------------------

class _PageEditorDialog extends StatefulWidget {
  const _PageEditorDialog({required this.attachment, required this.view, required this.exportService});
  final Attachment attachment;
  final String view;
  final ExportService exportService;

  @override
  State<_PageEditorDialog> createState() => _PageEditorDialogState();
}

class _PageEditorDialogState extends State<_PageEditorDialog> {
  List<EditablePage>? _pages;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final raster = await widget.exportService.pagesForEditing(widget.attachment, dpi: 120);
      if (!mounted) return;
      setState(() => _pages = raster.map((p) => EditablePage(page: p)).toList());
    } catch (e) {
      if (mounted) setState(() => _error = 'Не удалось подготовить страницы: $e');
    }
  }

  Future<void> _save() async {
    final pages = _pages;
    if (pages == null || pages.isEmpty) return;
    final controller = AppScope.read(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final bytes = await widget.exportService.buildEditedPdf(pages);
      final repo = controller.repo;
      final base = p.basenameWithoutExtension(widget.attachment.originalFilename);
      final res = await repo.addAttachmentBytes(widget.view, bytes, filename: '${base}_edited.pdf', mimeType: 'application/pdf', role: 'other', pageCount: pages.length);
      final att = res.attachment;
      if (att != null) {
        await controller.runOcrForAttachment(att.id);
      }
      await controller.refresh();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Не удалось сохранить PDF: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pages = _pages;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980, maxHeight: 840),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 10, 10),
              child: Row(children: [
                const SoftIcon(icon: Icons.auto_fix_high_rounded, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Редактор страниц', style: theme.textTheme.titleLarge),
                    Text('${widget.attachment.originalFilename} · поворот, порядок и удаление страниц. Результат сохраняется как новый PDF-файл.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ]),
                ),
                IconButton(tooltip: 'Закрыть', onPressed: _saving ? null : () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
              ]),
            ),
            const Divider(),
            Expanded(
              child: _error != null && pages == null
                  ? EmptyState(icon: Icons.error_outline_rounded, title: 'Ошибка подготовки страниц', message: _error!)
                  : pages == null
                      ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 12), Text('Рендер страниц…')]))
                      : pages.isEmpty
                          ? const EmptyState(icon: Icons.layers_clear_outlined, title: 'Нет страниц', message: 'Удалять последнюю оставшуюся страницу нельзя.')
                          : SingleChildScrollView(
                              padding: const EdgeInsets.all(18),
                              child: LayoutBuilder(builder: (context, c) {
                                final cols = c.maxWidth >= 760 ? 3 : (c.maxWidth >= 480 ? 2 : 1);
                                final w = (c.maxWidth - (cols - 1) * 12) / cols;
                                return Wrap(spacing: 12, runSpacing: 12, children: [
                                  for (var i = 0; i < pages.length; i++)
                                    SizedBox(
                                      width: w,
                                      child: Card(
                                        clipBehavior: Clip.antiAlias,
                                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                          Container(
                                            height: 200,
                                            color: theme.colorScheme.surfaceContainerHigh,
                                            child: Center(
                                              child: RotatedBox(quarterTurns: pages[i].rotationQuarterTurns, child: Image.memory(pages[i].page.imageBytes, fit: BoxFit.contain, gaplessPlayback: true)),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(8, 6, 4, 4),
                                            child: Row(children: [
                                              Text('Стр. ${i + 1}', style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
                                              const Spacer(),
                                              IconButton(tooltip: 'Повернуть на 90°', visualDensity: VisualDensity.compact, onPressed: _saving ? null : () => setState(() => _pages = PdfPageEditor.rotatePage(pages, i)), icon: const Icon(Icons.rotate_right_rounded, size: 19)),
                                              IconButton(tooltip: 'Переместить раньше', visualDensity: VisualDensity.compact, onPressed: _saving || i == 0 ? null : () => setState(() => _pages = PdfPageEditor.reorder(pages, i, i - 1)), icon: const Icon(Icons.arrow_back_rounded, size: 18)),
                                              IconButton(tooltip: 'Переместить позже', visualDensity: VisualDensity.compact, onPressed: _saving || i == pages.length - 1 ? null : () => setState(() => _pages = PdfPageEditor.reorder(pages, i, i + 1)), icon: const Icon(Icons.arrow_forward_rounded, size: 18)),
                                              IconButton(tooltip: 'Удалить страницу', visualDensity: VisualDensity.compact, onPressed: _saving || pages.length <= 1 ? null : () => setState(() => _pages = PdfPageEditor.removePage(pages, i)), icon: Icon(Icons.delete_outline_rounded, size: 19, color: theme.colorScheme.error)),
                                            ]),
                                          ),
                                        ]),
                                      ),
                                    ),
                                ]);
                              }),
                            ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Row(children: [
                Expanded(
                  child: Text(
                    _error ?? (_pages == null ? '' : 'Страниц: ${_pages!.length}. Исходное вложение не изменяется; новый PDF добавится в список вложений и будет распознан заново.'),
                    style: theme.textTheme.bodySmall?.copyWith(color: _error != null ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant, height: 1.35),
                  ),
                ),
                const SizedBox(width: 10),
                TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Отмена')),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _saving || _pages == null || _pages!.isEmpty ? null : _save,
                  icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: Text(_saving ? 'Сборка PDF…' : 'Сохранить как новый PDF'),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Bundle PDF export dialog
// -----------------------------------------------------------------------------

class BundleExportDialog extends StatefulWidget {
  const BundleExportDialog({super.key, required this.view, required this.redactions});
  final DocumentView view;
  final Map<String, Map<int, List<NormalizedRect>>> redactions;

  @override
  State<BundleExportDialog> createState() => _BundleExportDialogState();
}

class _BundleExportDialogState extends State<BundleExportDialog> {
  late final TextEditingController _title;
  final _watermark = TextEditingController();
  bool _includeTitle = true;
  bool _includeToc = true;
  late bool _prescriptionMode;
  CompressionPreset _preset = CompressionPreset.balanced;
  bool _building = false;
  double _progress = 0;
  String _stage = '';
  BuiltBundle? _built;
  String? _error;
  String? _savedInfo;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: '${widget.view.title} — пакет документов');
    _prescriptionMode = widget.view.doc.docType == 'prescription';
  }

  @override
  void dispose() {
    _title.dispose();
    _watermark.dispose();
    super.dispose();
  }

  Future<void> _build() async {
    final controller = AppScope.read(context);
    setState(() {
      _building = true;
      _progress = 0;
      _stage = 'Подготовка';
      _built = null;
      _error = null;
      _savedInfo = null;
    });
    try {
      final built = await controller.buildBundle(
        [widget.view],
        BundlePdfOptions(
          title: _title.text.trim().isEmpty ? widget.view.title : _title.text.trim(),
          includeTitlePage: _includeTitle,
          includeToc: _includeToc,
          watermarkText: _watermark.text.trim(),
          prescriptionMode: _prescriptionMode,
          preset: _preset,
          redactions: widget.redactions,
          vaultLabel: 'DocRadar',
        ),
        onProgress: (pr) {
          if (!mounted) return;
          setState(() {
            _progress = pr.fraction;
            _stage = pr.stage;
          });
        },
      );
      if (mounted) setState(() => _built = built);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _building = false);
    }
  }

  Future<void> _save() async {
    final built = _built;
    if (built == null) return;
    final safe = _title.text.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final name = '${safe.isEmpty ? "DocRadar_пакет" : safe}.pdf';
    final ok = await saveBytesInteractive(fileName: name, bytes: built.result.bytes, mimeType: 'application/pdf', dialogTitle: 'Сохранить PDF-пакет');
    if (!mounted) return;
    if (!ok) return;
    setState(() => _savedInfo = 'Файл «$name» сохранён. Вне зашифрованного хранилища он не защищён — удалите его после отправки.');
    try {
      final controller = AppScope.read(context);
      await controller.repo.patchDocument(
        widget.view.id,
        const DocumentsCompanion(),
        auditEvent: 'exported',
        auditPayload: {'format': 'bundle_pdf', 'pages': built.result.pageCount, 'size': built.result.bytes.length},
      );
      await controller.refresh();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalZones = widget.redactions.values.fold<int>(0, (s, m) => s + m.values.fold<int>(0, (a, l) => a + l.length));
    final built = _built;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 820),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 10, 10),
              child: Row(children: [
                const SoftIcon(icon: Icons.picture_as_pdf_rounded, color: DocRadarColors.trafficOverdue, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('PDF-пакет документа', style: theme.textTheme.titleLarge),
                    Text('${widget.view.title} · вложений: ${widget.view.attachments.length}${widget.view.doc.docType == 'prescription' ? ' · пунктов предписания: ${widget.view.actionItems.length}' : ''}', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ]),
                ),
                IconButton(tooltip: 'Закрыть', onPressed: _building ? null : () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
              ]),
            ),
            const Divider(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(controller: _title, decoration: const InputDecoration(labelText: 'Заголовок пакета', prefixIcon: Icon(Icons.title_rounded, size: 18))),
                    const SizedBox(height: 12),
                    TextField(controller: _watermark, decoration: const InputDecoration(labelText: 'Водяной знак (необязательно)', hintText: 'Например: КОПИЯ · ООО «Ромашка»', prefixIcon: Icon(Icons.branding_watermark_outlined, size: 18))),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Титульная страница'),
                      subtitle: const Text('Реквизиты документа, дата и статус светофора'),
                      value: _includeTitle,
                      onChanged: _building ? null : (v) => setState(() => _includeTitle = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Оглавление и закладки'),
                      subtitle: const Text('Навигация по вложениям и пунктам предписания'),
                      value: _includeToc,
                      onChanged: _building ? null : (v) => setState(() => _includeToc = v),
                    ),
                    if (widget.view.doc.docType == 'prescription')
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Режим предписания'),
                        subtitle: const Text('Титул с перечнем пунктов и отметками об исполнении'),
                        value: _prescriptionMode,
                        onChanged: _building ? null : (v) => setState(() => _prescriptionMode = v),
                      ),
                    const SizedBox(height: 10),
                    Text('Качество и размер', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in CompressionPreset.values)
                          ChoiceChip(
                            label: Text(p.label),
                            selected: _preset == p,
                            onSelected: _building ? null : (_) => setState(() => _preset = p),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: (totalZones > 0 ? DocRadarColors.trafficOverdue : theme.colorScheme.primary).withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        Icon(totalZones > 0 ? Icons.visibility_off_rounded : Icons.verified_user_outlined, size: 18, color: totalZones > 0 ? DocRadarColors.trafficOverdue : theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            totalZones > 0
                                ? 'Безопасное вычёркивание: будет применено зон — $totalZones. Они выжигаются в пикселях, восстановить скрытый текст из PDF будет невозможно.'
                                : 'Зоны вычёркивания не заданы. Их можно нарисовать во вкладке «Файлы» → «Безопасное вычёркивание».',
                            style: theme.textTheme.bodySmall?.copyWith(height: 1.4, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    Text('В PDF попадут только зашифрованные вложения, расшифрованные на время сборки в изолированной временной папке. Шрифты Roboto с кириллицей встроены в документ. Итоговый PDF сохраняется туда, куда вы укажете.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.45)),
                    if (_building) ...[
                      const SizedBox(height: 16),
                      Text(_stage.isEmpty ? 'Сборка…' : _stage, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: _progress > 0 ? _progress.clamp(0, 1) : null, minHeight: 6)),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: theme.colorScheme.errorContainer.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(10)),
                        child: Text(_error!, style: TextStyle(color: theme.colorScheme.onErrorContainer, fontSize: 13, height: 1.4)),
                      ),
                    ],
                    if (built != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: DocRadarColors.trafficOk.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14), border: Border.all(color: DocRadarColors.trafficOk.withValues(alpha: 0.35))),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            const Icon(Icons.check_circle_rounded, color: DocRadarColors.trafficOk, size: 20),
                            const SizedBox(width: 8),
                            Text('PDF-пакет готов', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                          ]),
                          const SizedBox(height: 8),
                          Wrap(spacing: 16, runSpacing: 6, children: [
                            _stat(theme, 'Страниц', '${built.result.pageCount}'),
                            _stat(theme, 'Размер', formatBytes(built.result.bytes.length)),
                            _stat(theme, 'Качество', '${built.result.builtWithQuality}%'),
                            _stat(theme, 'Исходный объём', formatBytes(built.estimatedSourceBytes)),
                            _stat(theme, 'Растеризовано страниц', '${built.pagesRendered}'),
                          ]),
                          if (built.result.outlineTitles.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text('Закладки: ${built.result.outlineTitles.take(6).join(' · ')}${built.result.outlineTitles.length > 6 ? '…' : ''}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                          ],
                        ]),
                      ),
                    ],
                    if (_savedInfo != null) ...[
                      const SizedBox(height: 12),
                      Text(_savedInfo!, style: theme.textTheme.bodySmall?.copyWith(color: DocRadarColors.trafficOk, fontWeight: FontWeight.w700, height: 1.4)),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
              child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: [
                TextButton(onPressed: _building ? null : () => Navigator.of(context).pop(), child: const Text('Закрыть')),
                OutlinedButton.icon(
                  onPressed: _building || widget.view.attachments.isEmpty ? null : _build,
                  icon: Icon(built == null ? Icons.play_arrow_rounded : Icons.refresh_rounded, size: 18),
                  label: Text(_building ? 'Сборка…' : (built == null ? 'Собрать PDF' : 'Пересобрать')),
                ),
                FilledButton.icon(
                  onPressed: _building || built == null ? null : _save,
                  icon: const Icon(Icons.save_alt_rounded, size: 18),
                  label: const Text('Сохранить PDF'),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(ThemeData theme, String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          Text(value, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        ],
      );
}

// -----------------------------------------------------------------------------
// QR label dialog
// -----------------------------------------------------------------------------

class QrLabelDialog extends StatefulWidget {
  const QrLabelDialog({super.key, required this.view});
  final DocumentView view;

  @override
  State<QrLabelDialog> createState() => _QrLabelDialogState();
}

class _QrLabelDialogState extends State<QrLabelDialog> {
  int _copies = 4;
  bool _busy = false;
  String? _message;
  bool _error = false;

  Future<void> _generate() async {
    final controller = AppScope.read(context);
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      final v = widget.view;
      final bytes = await controller.buildQrLabelPdf(
        uri: controller.docUri(v.id),
        title: v.title,
        subtitle: [v.docTypeRu, if ((v.doc.docNumber ?? '').isNotEmpty) '№ ${v.doc.docNumber}', if ((v.doc.ownerName ?? '').trim().isNotEmpty) v.doc.ownerName!.trim()].join(' · '),
        deadline: v.effectiveDueDate,
        storageLocation: v.doc.physicalLocation ?? '',
        copies: _copies,
      );
      final safe = v.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final ok = await saveBytesInteractive(fileName: 'QR_$safe.pdf', bytes: bytes, mimeType: 'application/pdf', dialogTitle: 'Сохранить лист QR-этикеток');
      if (!mounted) return;
      setState(() {
        _error = !ok && false;
        _message = ok ? 'Лист из $_copies QR-этикеток сохранён в PDF (A4, с кириллицей). Распечатайте и наклейте на папку или оригинал.' : null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = true;
          _message = 'Не удалось сформировать этикетки: ${e.toString().replaceFirst('Exception: ', '')}';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Row(children: [
        const SoftIcon(icon: Icons.qr_code_2_rounded, size: 36),
        const SizedBox(width: 10),
        const Expanded(child: Text('QR-этикетка для папки')),
      ]),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('QR-код ведёт на карточку «${widget.view.title}» по ссылке ${controllerUriLabel(widget.view.id)}. Внутри кода нет содержимого документа — только идентификатор.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.45)),
            const SizedBox(height: 14),
            Row(children: [
              const Text('Количество на листе A4: '),
              const Spacer(),
              IconButton.outlined(tooltip: 'Меньше', onPressed: _busy || _copies <= 1 ? null : () => setState(() => _copies--), icon: const Icon(Icons.remove_rounded, size: 18)),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('$_copies', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
              IconButton.outlined(tooltip: 'Больше', onPressed: _busy || _copies >= 12 ? null : () => setState(() => _copies++), icon: const Icon(Icons.add_rounded, size: 18)),
            ]),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(_message!, style: theme.textTheme.bodySmall?.copyWith(color: _error ? theme.colorScheme.error : DocRadarColors.trafficOk, fontWeight: FontWeight.w700, height: 1.4)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Закрыть')),
        FilledButton.icon(
          onPressed: _busy ? null : _generate,
          icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.qr_code_2_rounded, size: 18),
          label: Text(_busy ? 'Формирование…' : 'Сформировать и сохранить'),
        ),
      ],
    );
  }

  String controllerUriLabel(String id) => 'docradar://doc/$id';
}
