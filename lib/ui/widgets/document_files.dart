import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:printing/printing.dart';

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/database/app_database.dart';
import '../../core/ocr/ocr_field_parser.dart';
import '../../core/pdf/bundle_models.dart';
import '../../core/pdf/pdf_page_editor.dart';
import '../../core/utils/clipboard_guard.dart';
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
  final void Function(String attachmentId, Map<int, List<NormalizedRect>> zones)
  onRedactionsChanged;

  @override
  State<DocumentFilesTab> createState() => _DocumentFilesTabState();
}

class _DocumentFilesTabState extends State<DocumentFilesTab> {
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _selectedId =
        widget.initialAttachmentId ??
        (widget.view.attachments.isEmpty
            ? null
            : widget.view.attachments.first.id);
  }

  @override
  void didUpdateWidget(covariant DocumentFilesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final atts = widget.view.attachments;
    if (_selectedId == null || !atts.any((a) => a.id == _selectedId)) {
      _selectedId =
          widget.initialAttachmentId != null &&
              atts.any((a) => a.id == widget.initialAttachmentId)
          ? widget.initialAttachmentId
          : (atts.isEmpty ? null : atts.first.id);
    }
  }

  Future<void> _addFiles() async {
    final controller = AppScope.read(context);
    if (controller.importing) return;
    PickedFiles? picked;
    try {
      picked = await pickFilesInteractive(
        dialogTitle: 'Добавить файлы в документ',
      );
      if (picked.files.isEmpty) return;
      final results = await controller.addAttachmentsToDocument(
        widget.view.id,
        picked.files,
      );
      if (!mounted) return;
      final imported = results.where((r) => r.status == 'imported').length;
      final dup = results.where((r) => r.status == 'duplicate').length;
      final failed = results.where((r) => r.status == 'failed').length;
      final cancelled = results.where((r) => r.status == 'cancelled').length;
      final parts = [
        if (imported > 0) 'добавлено: $imported',
        if (dup > 0) 'дубликатов: $dup',
        if (cancelled > 0) 'отменено: $cancelled',
        if (failed > 0) 'ошибок: $failed',
      ];
      showSnack(
        context,
        parts.isEmpty ? 'Файлы обработаны.' : 'Готово · ${parts.join(' · ')}',
        error: failed > 0 && imported == 0,
      );
      final updated = controller.viewById(widget.view.id);
      if (updated != null && updated.attachments.isNotEmpty) {
        setState(() => _selectedId = updated.attachments.last.id);
      }
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось добавить файлы: $e', error: true);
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

    final header = LayoutBuilder(
      builder: (context, constraints) {
        final title = Text(
          'Вложения · ${atts.length}',
          style: theme.textTheme.titleMedium,
        );
        final actions = Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: controller.importing
                  ? null
                  : () => context.go('/scan?doc=${widget.view.id}'),
              icon: const Icon(Icons.document_scanner_outlined, size: 17),
              label: const Text('Сканировать'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                visualDensity: VisualDensity.compact,
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: controller.importing ? null : _addFiles,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Добавить'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        );
        if (constraints.maxWidth < 560) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, const SizedBox(height: 8), actions],
          );
        }
        return Row(
          children: [
            Expanded(child: title),
            const SizedBox(width: 8),
            actions,
          ],
        );
      },
    );

    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: 10),
        if (atts.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.attach_file_rounded,
                  size: 28,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 8),
                Text('Вложений пока нет', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  'Добавьте PDF или сканы — они будут зашифрованы и распознаны офлайн.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: controller.importing ? null : _addFiles,
                  icon: const Icon(Icons.upload_file_rounded, size: 17),
                  label: const Text('Выбрать файлы'),
                ),
              ],
            ),
          )
        else
          for (final att in atts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _AttachmentTile(
                key: ValueKey(att.id),
                attachment: att,
                selected: att.id == _selectedId,
                zonesCount:
                    widget.redactions[att.id]?.values.fold<int>(
                      0,
                      (s, l) => s + l.length,
                    ) ??
                    0,
                onTap: () => setState(() => _selectedId = att.id),
              ),
            ),
        if (atts.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Файлы хранятся в зашифрованном виде (AES-256-GCM, блоки 64 КиБ). Расшифровка выполняется только в памяти или во временной папке, которая очищается автоматически.',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ],
    );

    final preview = selected == null
        ? const Card(
            child: SizedBox(
              height: 340,
              child: EmptyState(
                icon: Icons.preview_outlined,
                title: 'Выберите вложение',
                message: 'Здесь появится просмотр файла, текст OCR и инструменты безопасного вычёркивания.',
              ),
            ),
          )
        : _AttachmentViewer(
            key: ValueKey(selected.id),
            attachment: selected,
            zones: widget.redactions[selected.id] ?? const {},
            onZonesChanged: (z) => widget.onRedactionsChanged(selected.id, z),
            onRemoved: () {
              final c = AppScope.read(context);
              final current = c.viewById(widget.view.id);
              setState(
                () => _selectedId =
                    current != null && current.attachments.isNotEmpty
                    ? current.attachments.first.id
                    : null,
              );
            },
            onOcrUpdated: () => AppScope.read(context).refresh(),
          );

    return LayoutBuilder(
      builder: (context, constraints) {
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
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [list, const SizedBox(height: 16), preview],
        );
      },
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    super.key,
    required this.attachment,
    required this.selected,
    required this.zonesCount,
    required this.onTap,
  });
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
      'cancelled' => ('OCR отменён', DocRadarColors.trafficNeutral),
      _ => ('Ожидает OCR', DocRadarColors.trafficNeutral),
    };
    return Material(
      color: selected
          ? theme.colorScheme.primary.withValues(alpha: 0.1)
          : theme.colorScheme.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
          child: Row(
            children: [
              _AttachmentThumb(attachment: a, isPdf: isPdf),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.originalFilename,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 13.5,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${ExportService.roleLabel(a.role)} · ${formatBytes(a.sizeBytes)} · ${a.pageCount} с.',
                      maxLines: 2,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 5,
                      runSpacing: 3,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: ocr.$2.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            a.ocrQualityScore != null && a.ocrStatus == 'done'
                                ? '${ocr.$1} · ${a.ocrQualityScore}%'
                                : ocr.$1,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: ocr.$2,
                              fontWeight: FontWeight.w700,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                        if (ExportService.isSignatureAttachment(a))
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary.withValues(
                                alpha: 0.14,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'ЭЦП',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w800,
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                        if (zonesCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black87,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Вычёркиваний: $zonesCount',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Decrypted preview thumbnail (`thumb_<uuid>.enc`, <= 30 KB JPEG) stored next
/// to the attachment blob. Falls back to a file-type icon while loading, when
/// no thumbnail exists or when the blob is remote-only.
class _AttachmentThumb extends StatefulWidget {
  const _AttachmentThumb({required this.attachment, required this.isPdf});
  final Attachment attachment;
  final bool isPdf;

  @override
  State<_AttachmentThumb> createState() => _AttachmentThumbState();
}

class _AttachmentThumbState extends State<_AttachmentThumb> {
  Uint8List? _bytes;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    final uuid = widget.attachment.thumbBlobUuid;
    if (uuid == null || uuid.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(uuid);
    });
  }

  @override
  void didUpdateWidget(covariant _AttachmentThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    final uuid = widget.attachment.thumbBlobUuid;
    final oldUuid = oldWidget.attachment.thumbBlobUuid;
    if (uuid == oldUuid) return;
    _loadToken++;
    _bytes = null;
    if (uuid == null || uuid.isEmpty) return;
    _load(uuid);
  }

  Future<void> _load(String uuid) async {
    final token = ++_loadToken;
    try {
      final controller = AppScope.read(context);
      if (!controller.isUnlocked || !controller.repo.blobs.exists(uuid)) return;
      final bytes = await controller.repo.blobs.decryptBytes(
        uuid,
        controller.vault.dek,
      );
      if (mounted &&
          token == _loadToken &&
          widget.attachment.thumbBlobUuid == uuid) {
        setState(() => _bytes = bytes);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return _fallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.memory(
        bytes,
        width: 44,
        height: 56,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _fallback(),
      ),
    );
  }

  Widget _fallback() => SoftIcon(
    icon: widget.isPdf ? Icons.picture_as_pdf_rounded : Icons.image_rounded,
    color: widget.isPdf
        ? DocRadarColors.trafficOverdue
        : DocRadarColors.trafficInProgress,
    size: 38,
  );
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
  final _excludedSuggestionFields = <String>{};
  bool _showOcr = false;
  bool _ocrBusy = false;
  String? _ocrMessage;
  final _pdfController = PdfViewerController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _AttachmentViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final a = widget.attachment;
    final b = oldWidget.attachment;
    if (a.id != b.id) return;
    if (a.blobUuid != b.blobUuid || a.sha256Hash != b.sha256Hash) {
      setState(() {
        _loading = true;
        _error = null;
        _bytes = null;
      });
      _load();
      return;
    }
    if ((a.hlcUpdatedAt != b.hlcUpdatedAt || a.ocrStatus != b.ocrStatus) &&
        !_ocrBusy) {
      _reloadStoredOcr();
    }
  }

  Future<void> _reloadStoredOcr() async {
    final controller = AppScope.read(context);
    final text = await controller.ocrTextForAttachment(widget.attachment);
    if (!mounted) return;
    setState(() {
      _ocrText = text;
      _suggestions = _suggestionsFromText(controller, text);
      _excludedSuggestionFields.clear();
    });
  }

  OcrSuggestions? _suggestionsFromText(AppController controller, String text) {
    if (text.trim().isEmpty) return null;
    return OcrFieldParser(calendar: controller.calendar)
        .parse(text, today: controller.repo.today);
  }

  Future<void> _load() async {
    final controller = AppScope.read(context);
    final att = widget.attachment;
    try {
      if (!controller.repo.blobs.exists(att.blobUuid)) {
        // On-demand / hybrid policy: the blob may live only on a paired device.
        final fetched = await controller.ensureAttachmentAvailable(att);
        if (!fetched) {
          if (mounted) {
            setState(() {
              _error = 'Файл ещё не загружен на это устройство. Включите синхронизацию с устройством, где он есть, и повторите попытку.';
              _loading = false;
            });
          }
          return;
        }
      }
      final bytes = await controller.repo.blobs.decryptBytes(
        att.blobUuid,
        controller.repo.dek,
        expectedSha256: att.sha256Hash,
      );
      final text = await controller.ocrTextForAttachment(att);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _ocrText = text;
        _suggestions = _suggestionsFromText(controller, text);
        _excludedSuggestionFields.clear();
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
    final ok = await saveBytesInteractive(
      fileName: widget.attachment.originalFilename,
      bytes: bytes,
      mimeType: widget.attachment.mimeType,
      dialogTitle: 'Сохранить оригинал файла',
    );
    if (mounted)
      showSnack(
        context,
        ok
            ? 'Файл сохранён (без шифрования — храните осторожно).'
            : 'Сохранение отменено.',
        error: false,
      );
  }

  Future<void> _printOriginal() async {
    final bytes = _bytes;
    if (bytes == null) return;
    try {
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: widget.attachment.originalFilename,
      );
    } catch (e) {
      if (mounted)
        showSnack(
          context,
          'Не удалось открыть диалог печати: ${e.toString().replaceFirst('Exception: ', '')}',
          error: true,
        );
    }
  }

  Future<void> _runOcr() async {
    final controller = AppScope.read(context);
    if (controller.ocrRunningIds.isNotEmpty) {
      setState(
        () => _ocrMessage = 'Распознавание уже выполняется. Дождитесь завершения текущей операции.',
      );
      return;
    }
    controller.cancelRequested = false;
    setState(() {
      _ocrBusy = true;
      _ocrMessage = null;
    });
    try {
      final job = await controller.runOcrForAttachment(widget.attachment.id);
      if (!mounted) return;
      if (job == null) {
        setState(
          () => _ocrMessage =
              controller.errorMessage ?? 'Не удалось выполнить распознавание.',
        );
      } else {
        final o = job.outcome;
        setState(() {
          _ocrText = o.text;
          _suggestions = job.suggestions;
          _excludedSuggestionFields.clear();
          _showOcr = true;
          _ocrMessage = o.preservedExistingText
              ? (o.engineMessage ?? 'Сохранён прежний текст OCR.')
              : switch (o.status) {
                  OcrStatus.done =>
                    '${o.usedTextLayer ? 'Текст извлечён из PDF' : 'Распознано офлайн'} · качество ${o.qualityScore}%'
                        '${o.meanConfidence != null ? ' · уверенность ${o.meanConfidence!.round()}%' : ''}'
                        '${o.retried ? ' · выполнен повтор' : ''}'
                        '${o.qualityReason != null ? ' · ${o.qualityReason}' : ''}'
                        '${o.engineMessage != null ? ' · ${o.engineMessage}' : ''}',
                  OcrStatus.lowQuality =>
                    'Низкое качество: ${o.qualityReason ?? o.qualityScore}%. Проверьте поля вручную и при необходимости повторите OCR с настройками «Ч/Б документ» или другим PSM.',
                  OcrStatus.empty =>
                    o.engineMessage ?? 'Текст на изображении не обнаружен.',
                  OcrStatus.engineUnavailable =>
                    o.engineMessage ?? 'Движок OCR недоступен.',
                  OcrStatus.failed =>
                    o.engineMessage ?? 'Ошибка распознавания.',
                  OcrStatus.cancelled => 'Распознавание отменено.',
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
    final selected = s.chips
        .map((c) => c.field)
        .where((f) => !_excludedSuggestionFields.contains(f))
        .toSet();
    if (selected.isEmpty) {
      showSnack(context, 'Не выбрано ни одной подсказки.', error: true);
      return;
    }
    final controller = AppScope.read(context);
    await controller.applyOcrSuggestions(
      widget.attachment.documentId,
      s.filterFields(selected),
    );
    if (!mounted) return;
    setState(() {
      _suggestions = null;
      _excludedSuggestionFields.clear();
    });
    showSnack(
      context,
      'Выбранные подсказки OCR применены к пустым полям карточки.',
    );
  }

  Future<void> _enhanceOcrWithAi() async {
    final controller = AppScope.read(context);
    if (_ocrText.trim().isEmpty) return;
    final cfg = controller.currentAiRoutingConfig;
    if (!cfg.isEnabled) {
      showSnack(
        context,
        'Сначала включите локальный ИИ или API в «Автосортировка и правила».',
      );
      return;
    }
    setState(() => _ocrMessage = 'Улучшение OCR через ИИ…');
    final res = await controller.aiRouter.enhanceOcrWithAi(
      config: cfg,
      ocrText: _ocrText,
      title: widget.attachment.originalFilename,
    );
    if (!mounted) return;
    if (res == null) {
      setState(() => _ocrMessage = 'Не удалось получить ответ от ИИ.');
      return;
    }
    setState(() => _ocrMessage = null);
    final apply = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Результат улучшения OCR (ИИ)'),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (res.summary.isNotEmpty) ...[
                  Text(
                    'Краткая сводка:',
                    style: Theme.of(ctx).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 4),
                  SelectableText(res.summary),
                  const SizedBox(height: 12),
                ],
                if (res.cleanedText.isNotEmpty) ...[
                  Text(
                    'Исправленный текст:',
                    style: Theme.of(ctx).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    res.cleanedText,
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          if (res.cleanedText.isNotEmpty)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Применить к OCR'),
            ),
        ],
      ),
    );
    if (apply == true && res.cleanedText.isNotEmpty && mounted) {
      await controller.updateOcrTextManually(
        widget.attachment.id,
        res.cleanedText,
      );
      if (mounted) {
        setState(() {
          _ocrText = res.cleanedText;
          _ocrMessage = 'Текст OCR обновлён с помощью ИИ.';
        });
      }
    }
  }

  Future<void> _copyOcrText() async {
    if (_ocrText.trim().isEmpty) return;
    await ClipboardGuard.copy(_ocrText.trim());
    if (!mounted) return;
    showSnack(
      context,
      'Текст OCR скопирован. При блокировке буфер обмена будет очищен.',
    );
  }

  Future<void> _editOcrText() async {
    final controller = AppScope.read(context);
    if (_loading) {
      setState(
        () => _ocrMessage =
            'Дождитесь расшифровки вложения перед правкой текста OCR.',
      );
      return;
    }
    if (controller.ocrRunningIds.isNotEmpty) {
      setState(
        () => _ocrMessage = 'Распознавание уже выполняется. Дождитесь завершения перед ручной правкой текста.',
      );
      return;
    }
    final currentText = await controller.ocrTextForAttachment(
      widget.attachment,
    );
    if (!mounted) return;
    final textCtrl = TextEditingController(text: currentText);
    final edited = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Редактирование текста OCR'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: textCtrl,
            minLines: 6,
            maxLines: 14,
            decoration: const InputDecoration(
              labelText: 'Распознанный текст',
              helperText: 'Правки сохраняются в зашифрованной БД и переиндексируются для поиска.',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(textCtrl.text),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    if (edited == null || !mounted) return;
    final job = await controller.updateOcrTextManually(
      widget.attachment.id,
      edited,
    );
    if (!mounted) return;
    if (job == null) {
      setState(
        () => _ocrMessage =
            controller.errorMessage ?? 'Не удалось сохранить текст OCR.',
      );
      return;
    }
    setState(() {
      _ocrText = job.outcome.text;
      _suggestions = job.suggestions;
      _excludedSuggestionFields.clear();
      _showOcr = true;
      _ocrMessage =
          'Текст OCR сохранён · качество ${job.outcome.qualityScore}%';
    });
    widget.onOcrUpdated();
  }

  Future<void> _changeRole(String role) async {
    final controller = AppScope.read(context);
    await controller.repo.setAttachmentRole(widget.attachment.id, role);
    await controller.refresh();
  }

  Future<void> _remove() async {
    final ok = await confirmAction(
      context,
      title: 'Удалить вложение?',
      message:
          'Файл «${widget.attachment.originalFilename}» будет удалён из документа. Если он больше нигде не используется, зашифрованный файл также удаляется.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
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
      builder: (_) => _RedactionDialog(
        attachment: widget.attachment,
        initialZones: widget.zones,
        exportService: controller.exportService!,
      ),
    );
    if (result != null && mounted) {
      widget.onZonesChanged(result);
      final total = result.values.fold<int>(0, (s, l) => s + l.length);
      showSnack(
        context,
        total == 0
            ? 'Зоны вычёркивания очищены.'
            : 'Зон безопасного вычёркивания: $total. Они будут применены при экспорте PDF-пакета.',
      );
    }
  }

  Future<void> _openPageEditor() async {
    final controller = AppScope.read(context);
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PageEditorDialog(
        attachment: widget.attachment,
        view: widget.attachment.documentId,
        exportService: controller.exportService!,
      ),
    );
    if (changed == true && mounted) {
      showSnack(
        context,
        'Новый PDF из отредактированных страниц добавлен во вложения.',
      );
      widget.onOcrUpdated();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = AppScope.of(context);
    final att = widget.attachment;
    final isPdf = PdfRenderService.isPdfMime(
      att.mimeType,
      att.originalFilename,
    );
    final isImage = PdfRenderService.isImageMime(
      att.mimeType,
      att.originalFilename,
    );
    final bytes = _bytes;
    final zonesTotal = widget.zones.values.fold<int>(0, (s, l) => s + l.length);

    Widget viewer;
    if (_loading) {
      viewer = const SizedBox(
        height: 420,
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (_error != null) {
      viewer = SizedBox(
        height: 300,
        child: EmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Не удалось расшифровать файл',
          message: _error!,
        ),
      );
    } else if (bytes == null) {
      viewer = const SizedBox(
        height: 200,
        child: Center(child: Text('Нет данных')),
      );
    } else if (isPdf) {
      viewer = Container(
        height: 560,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: PdfViewer.data(
          bytes,
          sourceName:
              '${att.id}_${att.sha256Hash.substring(0, math.min(8, att.sha256Hash.length))}',
          controller: _pdfController,
          params: PdfViewerParams(
            backgroundColor: theme.colorScheme.surfaceContainerHigh,
            margin: 10,
            maxScale: 6,
          ),
        ),
      );
    } else if (isImage) {
      viewer = Container(
        height: 480,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 7,
          boundaryMargin: const EdgeInsets.all(60),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
      );
    } else {
      viewer = Container(
        height: 220,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: EmptyState(
          icon: Icons.insert_drive_file_outlined,
          title: 'Предпросмотр недоступен',
          message:
              'Формат ${att.mimeType} нельзя показать на устройстве. Файл сохранён в зашифрованном виде — его можно скачать.',
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          att.originalFilename,
                          style: theme.textTheme.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${formatBytes(att.sizeBytes)} · ${att.pageCount} ${pluralRu(att.pageCount, 'страница', 'страницы', 'страниц')} · SHA-256 ${att.sha256Hash.substring(0, math.min(12, att.sha256Hash.length))}…',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Роль вложения',
                    onSelected: _changeRole,
                    itemBuilder: (ctx) => [
                      for (final e
                          in ExportService.attachmentRoleLabels.entries)
                        PopupMenuItem(
                          value: e.key,
                          child: Row(
                            children: [
                              Icon(
                                e.key == att.role
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Text(e.value),
                            ],
                          ),
                        ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.08,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ExportService.roleLabel(att.role),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.expand_more_rounded,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: bytes == null ? null : _downloadOriginal,
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: const Text('Скачать оригинал'),
                  ),
                  if (isPdf)
                    OutlinedButton.icon(
                      onPressed: bytes == null ? null : _printOriginal,
                      icon: const Icon(Icons.print_rounded, size: 17),
                      label: const Text('Печать'),
                    ),
                  OutlinedButton.icon(
                    onPressed: _ocrBusy ? null : _runOcr,
                    icon: _ocrBusy
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.document_scanner_outlined, size: 17),
                    label: Text(
                      _ocrBusy
                          ? 'Распознавание…'
                          : (att.ocrStatus == 'pending'
                                ? 'Распознать текст'
                                : 'Распознать заново'),
                    ),
                  ),
                  if (_ocrBusy)
                    OutlinedButton.icon(
                      onPressed: () =>
                          AppScope.read(context).cancelRequested = true,
                      icon: const Icon(Icons.cancel_outlined, size: 17),
                      label: const Text('Отменить'),
                    ),
                  if (_ocrText.isNotEmpty || att.ocrStatus != 'pending')
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _showOcr = !_showOcr),
                      icon: Icon(
                        _showOcr
                            ? Icons.text_fields_rounded
                            : Icons.subject_rounded,
                        size: 17,
                      ),
                      label: Text(_showOcr ? 'Скрыть текст OCR' : 'Текст OCR'),
                    ),
                  if (_ocrText.trim().isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: _copyOcrText,
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Копировать текст'),
                    ),
                  if (_ocrText.trim().isNotEmpty &&
                      controller.currentAiRoutingConfig.isEnabled)
                    OutlinedButton.icon(
                      onPressed: (_ocrBusy || _loading)
                          ? null
                          : _enhanceOcrWithAi,
                      icon: const Icon(Icons.auto_awesome_outlined, size: 17),
                      label: const Text('Улучшить ИИ'),
                    ),
                  OutlinedButton.icon(
                    onPressed: (_ocrBusy || _loading) ? null : _editOcrText,
                    icon: const Icon(Icons.edit_note_rounded, size: 17),
                    label: const Text('Изменить текст'),
                  ),
                  if (isPdf || isImage) ...[
                    OutlinedButton.icon(
                      onPressed: _loading || bytes == null
                          ? null
                          : _openRedaction,
                      icon: const Icon(Icons.visibility_off_rounded, size: 17),
                      label: Text(
                        zonesTotal > 0
                            ? 'Вычёркивание ($zonesTotal)'
                            : 'Безопасное вычёркивание',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: zonesTotal > 0
                            ? DocRadarColors.trafficOverdue
                            : null,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _loading || bytes == null
                          ? null
                          : _openPageEditor,
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                      label: const Text('Редактор страниц'),
                    ),
                  ],
                  IconButton(
                    tooltip: 'Удалить вложение',
                    onPressed: _remove,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
              if (_ocrMessage != null || _ocrBusy) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_ocrBusy) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value:
                                controller.ocrProgressByAttachment[att.id] ?? 0,
                            minHeight: 4,
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                      Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _ocrMessage ?? 'Распознавание текста…',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        viewer,
        if (_showOcr) ...[
          const SizedBox(height: 12),
          SectionCard(
            title: 'Распознанный текст',
            subtitle: att.ocrQualityScore != null
                ? 'Качество ${att.ocrQualityScore}% · статус «${_ocrStatusRu(att.ocrStatus)}»'
                : 'Текст хранится в базе в сжатом виде и участвует в полнотекстовом поиске',
            icon: Icons.text_snippet_outlined,
            child: _ocrText.trim().isEmpty
                ? Text(
                    'Текст ещё не распознан. Нажмите «Распознать текст» или заполните поля карточки вручную.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        _ocrText.trim(),
                        style: theme.textTheme.bodySmall?.copyWith(
                          height: 1.5,
                          fontFamily: 'DocRadarMono',
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
        if (_suggestions != null && _suggestions!.chips.isNotEmpty) ...[
          const SizedBox(height: 12),
          SectionCard(
            title: 'Подсказки по реквизитам',
            subtitle: 'Нажмите на чип, чтобы исключить или включить поле. Заполняются только пустые поля — введённые данные не перезаписываются.',
            icon: Icons.auto_awesome_rounded,
            trailing: FilledButton.tonalIcon(
              onPressed: _applySuggestions,
              icon: const Icon(Icons.done_rounded, size: 16),
              label: const Text('Применить выбранное'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                visualDensity: VisualDensity.compact,
              ),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in _suggestions!.chips)
                  FilterChip(
                    key: ValueKey('ocr-chip-${c.field}'),
                    selected: !_excludedSuggestionFields.contains(c.field),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        _excludedSuggestionFields.remove(c.field);
                      } else {
                        _excludedSuggestionFields.add(c.field);
                      }
                    }),
                    avatar: Icon(
                      c.isDate
                          ? Icons.event_rounded
                          : Icons.label_important_outline_rounded,
                      size: 15,
                    ),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 230),
                      child: Text(
                        '${c.label}: ${c.displayValue ?? c.value}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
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
    'cancelled' => 'отменено',
    _ => 'ожидает',
  };
}

// -----------------------------------------------------------------------------
// Safe Redaction dialog
// -----------------------------------------------------------------------------

class _RedactionDialog extends StatefulWidget {
  const _RedactionDialog({
    required this.attachment,
    required this.initialZones,
    required this.exportService,
  });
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
    _zones = {
      for (final e in widget.initialZones.entries) e.key: [...e.value],
    };
    _load();
  }

  Future<void> _load() async {
    try {
      final pages = await widget.exportService.pagesForEditing(
        widget.attachment,
        dpi: 110,
      );
      if (!mounted) return;
      setState(() => _pages = pages);
    } catch (e) {
      if (mounted)
        setState(() => _error = 'Не удалось подготовить страницы: $e');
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

  Rect _zoneRect(NormalizedRect z, Rect img) => Rect.fromLTWH(
    img.left + z.left * img.width,
    img.top + z.top * img.height,
    z.width * img.width,
    z.height * img.height,
  );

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
              child: Row(
                children: [
                  const SoftIcon(
                    icon: Icons.visibility_off_rounded,
                    color: DocRadarColors.trafficOverdue,
                    size: 38,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Безопасное вычёркивание',
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          '${widget.attachment.originalFilename} · проведите пальцем или мышью по области, которую нужно скрыть',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: _error != null
                  ? EmptyState(
                      icon: Icons.error_outline_rounded,
                      title: 'Ошибка подготовки страниц',
                      message: _error!,
                    )
                  : pages == null
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Рендер страниц во временную папку…'),
                        ],
                      ),
                    )
                  : Column(
                      children: [
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final page = pages[_pageIndex];
                                final iw = page.width.toDouble();
                                final ih = page.height.toDouble();
                                final boxW = constraints.maxWidth;
                                final boxH = constraints.maxHeight;
                                final scale = math.min(boxW / iw, boxH / ih);
                                final dw = iw * scale;
                                final dh = ih * scale;
                                final imgRect = Rect.fromLTWH(
                                  (boxW - dw) / 2,
                                  (boxH - dh) / 2,
                                  dw,
                                  dh,
                                );
                                _imageRect = imgRect;
                                final zones = _currentZones;
                                return GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanStart: (d) => setState(() {
                                    _dragStart = d.localPosition;
                                    _draftRect = Rect.fromPoints(
                                      d.localPosition,
                                      d.localPosition,
                                    );
                                  }),
                                  onPanUpdate: (d) => setState(() {
                                    if (_dragStart != null)
                                      _draftRect = Rect.fromPoints(
                                        _dragStart!,
                                        d.localPosition,
                                      );
                                  }),
                                  onPanEnd: (_) {
                                    final draft = _draftRect;
                                    final normalized = draft == null
                                        ? null
                                        : _toNormalized(draft);
                                    setState(() {
                                      _dragStart = null;
                                      _draftRect = null;
                                      if (normalized != null) {
                                        _zones[_pageIndex] = [
                                          ..._currentZones,
                                          normalized,
                                        ];
                                      }
                                    });
                                  },
                                  child: Stack(
                                    children: [
                                      Positioned.fromRect(
                                        rect: imgRect,
                                        child: IgnorePointer(
                                          child: Image.memory(
                                            page.imageBytes,
                                            fit: BoxFit.fill,
                                            gaplessPlayback: true,
                                          ),
                                        ),
                                      ),
                                      for (final z in zones)
                                        Positioned.fromRect(
                                          rect: _zoneRect(z, imgRect),
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(
                                                alpha: 0.72,
                                              ),
                                              border: Border.all(
                                                color: const Color(0xFFFF5252),
                                                width: 2,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(2),
                                            ),
                                          ),
                                        ),
                                      if (_draftRect != null)
                                        Positioned.fromRect(
                                          rect: _draftRect!,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(
                                                alpha: 0.45,
                                              ),
                                              border: Border.all(
                                                color: const Color(0xFFFFD54F),
                                                width: 2,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            IconButton.outlined(
                              tooltip: 'Предыдущая страница',
                              onPressed: _pageIndex > 0
                                  ? () => setState(() {
                                      _pageIndex--;
                                      _draftRect = null;
                                      _dragStart = null;
                                    })
                                  : null,
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            Text(
                              'Страница ${_pageIndex + 1} из ${pages.length}',
                              style: theme.textTheme.titleSmall,
                            ),
                            IconButton.outlined(
                              tooltip: 'Следующая страница',
                              onPressed: _pageIndex < pages.length - 1
                                  ? () => setState(() {
                                      _pageIndex++;
                                      _draftRect = null;
                                      _dragStart = null;
                                    })
                                  : null,
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                            OutlinedButton.icon(
                              onPressed: _currentZones.isEmpty
                                  ? null
                                  : () => _setZones(
                                      _currentZones.sublist(
                                        0,
                                        _currentZones.length - 1,
                                      ),
                                    ),
                              icon: const Icon(Icons.undo_rounded, size: 17),
                              label: const Text('Отменить'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _currentZones.isEmpty
                                  ? null
                                  : () => _setZones(const []),
                              icon: const Icon(
                                Icons.layers_clear_rounded,
                                size: 17,
                              ),
                              label: const Text('Очистить страницу'),
                            ),
                          ],
                        ),
                        if (pages.length > 1 && pages.length <= 14) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: [
                              for (var i = 0; i < pages.length; i++)
                                ChoiceChip(
                                  label: Text('${i + 1}'),
                                  selected: i == _pageIndex,
                                  avatar: (_zones[i]?.isNotEmpty ?? false)
                                      ? const Icon(
                                          Icons.block_rounded,
                                          size: 13,
                                          color: Color(0xFFFF5252),
                                        )
                                      : null,
                                  onSelected: (_) => setState(() {
                                    _pageIndex = i;
                                    _draftRect = null;
                                    _dragStart = null;
                                  }),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 16,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Зоны выжигаются в пикселях растра при сборке PDF-пакета: содержимое под ними не попадает в готовый файл. Всего зон: $totalZones.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Отмена'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () => Navigator.of(context).pop(_zones),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Сохранить зоны'),
                      ),
                    ],
                  ),
                ],
              ),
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
  const _PageEditorDialog({
    required this.attachment,
    required this.view,
    required this.exportService,
  });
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
      final raster = await widget.exportService.pagesForEditing(
        widget.attachment,
        dpi: 120,
      );
      if (!mounted) return;
      setState(
        () => _pages = raster.map((p) => EditablePage(page: p)).toList(),
      );
    } catch (e) {
      if (mounted)
        setState(() => _error = 'Не удалось подготовить страницы: $e');
    }
  }

  Future<void> _addPages() async {
    final picked = await pickFilesInteractive(
      dialogTitle: 'Добавить страницы из PDF или изображений',
    );
    if (picked.files.isEmpty || !mounted) return;
    try {
      final added = await widget.exportService.rasterizeExternalFiles(
        picked.files,
      );
      if (!mounted) return;
      setState(
        () => _pages = PdfPageEditor.appendPages(_pages ?? const [], added),
      );
      if (added.isNotEmpty && mounted)
        showSnack(context, 'Добавлено страниц: ${added.length}.');
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось добавить страницы: $e', error: true);
    } finally {
      await picked.disposeTemporary();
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
      final base = p.basenameWithoutExtension(
        widget.attachment.originalFilename,
      );
      final res = await repo.addAttachmentBytes(
        widget.view,
        bytes,
        filename: '${base}_edited.pdf',
        mimeType: 'application/pdf',
        role: 'other',
        pageCount: pages.length,
      );
      final att = res.attachment;
      if (att != null) {
        controller.cancelRequested = false;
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
              child: Row(
                children: [
                  const SoftIcon(icon: Icons.auto_fix_high_rounded, size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Редактор страниц',
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          '${widget.attachment.originalFilename} · поворот, порядок и удаление страниц. Результат сохраняется как новый PDF-файл.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _addPages,
                    icon: const Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 17,
                    ),
                    label: const Text('Добавить страницы'),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Закрыть',
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: _error != null && pages == null
                  ? EmptyState(
                      icon: Icons.error_outline_rounded,
                      title: 'Ошибка подготовки страниц',
                      message: _error!,
                    )
                  : pages == null
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Рендер страниц…'),
                        ],
                      ),
                    )
                  : pages.isEmpty
                  ? const EmptyState(
                      icon: Icons.layers_clear_outlined,
                      title: 'Нет страниц',
                      message: 'Удалять последнюю оставшуюся страницу нельзя.',
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(18),
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final cols = c.maxWidth >= 760
                              ? 3
                              : (c.maxWidth >= 480 ? 2 : 1);
                          final w = (c.maxWidth - (cols - 1) * 12) / cols;
                          return Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              for (var i = 0; i < pages.length; i++)
                                SizedBox(
                                  width: w,
                                  child: Card(
                                    clipBehavior: Clip.antiAlias,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Container(
                                          height: 200,
                                          color: theme
                                              .colorScheme
                                              .surfaceContainerHigh,
                                          child: Center(
                                            child: RotatedBox(
                                              quarterTurns:
                                                  pages[i].rotationQuarterTurns,
                                              child: Image.memory(
                                                pages[i].page.imageBytes,
                                                fit: BoxFit.contain,
                                                gaplessPlayback: true,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            8,
                                            6,
                                            4,
                                            4,
                                          ),
                                          child: Row(
                                            children: [
                                              Text(
                                                'Стр. ${i + 1}',
                                                style: theme
                                                    .textTheme
                                                    .labelMedium
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                              const Spacer(),
                                              IconButton(
                                                tooltip: 'Повернуть на 90°',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed: _saving
                                                    ? null
                                                    : () => setState(
                                                        () => _pages =
                                                            PdfPageEditor.rotatePage(
                                                              pages,
                                                              i,
                                                            ),
                                                      ),
                                                icon: const Icon(
                                                  Icons.rotate_right_rounded,
                                                  size: 19,
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: 'Переместить раньше',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed: _saving || i == 0
                                                    ? null
                                                    : () => setState(
                                                        () => _pages =
                                                            PdfPageEditor.reorder(
                                                              pages,
                                                              i,
                                                              i - 1,
                                                            ),
                                                      ),
                                                icon: const Icon(
                                                  Icons.arrow_back_rounded,
                                                  size: 18,
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: 'Переместить позже',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed:
                                                    _saving ||
                                                        i == pages.length - 1
                                                    ? null
                                                    : () => setState(
                                                        () => _pages =
                                                            PdfPageEditor.reorder(
                                                              pages,
                                                              i,
                                                              i + 1,
                                                            ),
                                                      ),
                                                icon: const Icon(
                                                  Icons.arrow_forward_rounded,
                                                  size: 18,
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: 'Удалить страницу',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed:
                                                    _saving || pages.length <= 1
                                                    ? null
                                                    : () => setState(
                                                        () => _pages =
                                                            PdfPageEditor.removePage(
                                                              pages,
                                                              i,
                                                            ),
                                                      ),
                                                icon: Icon(
                                                  Icons.delete_outline_rounded,
                                                  size: 19,
                                                  color:
                                                      theme.colorScheme.error,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _error ??
                          (_pages == null
                              ? ''
                              : 'Страниц: ${_pages!.length}. Исходное вложение не изменяется; новый PDF добавится в список вложений и будет распознан заново.'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: _error != null
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('Отмена'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _saving || _pages == null || _pages!.isEmpty
                        ? null
                        : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.picture_as_pdf_rounded, size: 18),
                    label: Text(
                      _saving ? 'Сборка PDF…' : 'Сохранить как новый PDF',
                    ),
                  ),
                ],
              ),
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
  const BundleExportDialog({
    super.key,
    this.view,
    this.docs = const [],
    required this.redactions,
    this.initialMode = 'pdf',
  });

  final DocumentView? view;
  final List<DocumentView> docs;
  final Map<String, Map<int, List<NormalizedRect>>> redactions;
  final String initialMode;

  List<DocumentView> get allDocs =>
      docs.isNotEmpty ? docs : (view == null ? const [] : [view!]);

  @override
  State<BundleExportDialog> createState() => _BundleExportDialogState();
}

class _BundleExportDialogState extends State<BundleExportDialog> {
  late final TextEditingController _title;
  final _watermark = TextEditingController();
  final _password = TextEditingController();
  late List<DocumentView> _docs;
  late String _mode;
  bool _includeTitle = true;
  bool _includeToc = true;
  bool _zipFolders = true;
  bool _encryptZip = false;
  late bool _prescriptionMode;
  CompressionPreset _preset = CompressionPreset.balanced;
  List<SavedPreset> _presets = const [];
  bool _building = false;
  double _progress = 0;
  String _stage = '';
  BuiltBundle? _built;
  Uint8List? _zipBytes;
  String? _error;
  String? _savedInfo;

  @override
  void initState() {
    super.initState();
    _docs = List<DocumentView>.from(widget.allDocs);
    _mode = widget.initialMode == 'zip' ? 'zip' : 'pdf';
    _title = TextEditingController(
      text: _docs.length == 1
          ? '${_docs.first.title} — пакет документов'
          : 'Пакет документов',
    );
    _prescriptionMode =
        _docs.length == 1 && _docs.first.doc.docType == 'prescription';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadPresets();
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _watermark.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _loadPresets() async {
    try {
      final list = await AppScope.read(context).repo
          .savedPresets('export_bundle');
      if (mounted) setState(() => _presets = list);
    } catch (_) {}
  }

  Future<void> _savePreset() async {
    final nameCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сохранить пресет пакета'),
        content: SizedBox(
          width: 340,
          child: TextField(
            controller: nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Название',
              hintText: 'Например, «Дорожный пакет»',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, nameCtrl.text.trim()),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await AppScope.read(context).repo.savePreset('export_bundle', name, {
        'docIds': _docs.map((d) => d.id).toList(),
        'mode': _mode,
        'title': _title.text.trim(),
      });
      await _loadPresets();
      if (mounted) showSnack(context, 'Пресет пакета «$name» сохранён.');
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось сохранить пресет: $e', error: true);
    }
  }

  Future<void> _applyPreset(SavedPreset preset) async {
    try {
      final controller = AppScope.read(context);
      final map = (jsonDecode(preset.configJson) as Map)
          .cast<String, dynamic>();
      final ids = (map['docIds'] as List? ?? const [])
          .map((e) => e.toString())
          .toSet();
      final byId = {for (final v in controller.visibleViews) v.id: v};
      final picked = ids
          .map((id) => byId[id])
          .whereType<DocumentView>()
          .toList();
      if (picked.isEmpty) {
        if (mounted)
          showSnack(
            context,
            'Документы из пресета не найдены — возможно, они удалены.',
            error: true,
          );
        return;
      }
      setState(() {
        _docs = picked;
        if (map['mode'] == 'zip' || map['mode'] == 'pdf')
          _mode = map['mode'] as String;
        _built = null;
        _zipBytes = null;
        _error = null;
        _savedInfo = null;
      });
    } catch (_) {
      if (mounted)
        showSnack(context, 'Не удалось применить пресет пакета.', error: true);
    }
  }

  Future<void> _deletePreset(SavedPreset preset) async {
    await AppScope.read(context).repo.deletePreset(preset.id);
    await _loadPresets();
  }

  Future<void> _build() async {
    final controller = AppScope.read(context);
    setState(() {
      _building = true;
      _progress = 0;
      _stage = 'Подготовка';
      _built = null;
      _zipBytes = null;
      _error = null;
      _savedInfo = null;
    });
    try {
      void onProgress(BundleBuildProgress pr) {
        if (!mounted) return;
        setState(() {
          _progress = pr.fraction;
          _stage = pr.stage;
        });
      }

      if (_mode == 'zip') {
        final bytes = await controller.buildBundleZip(
          _docs,
          title: _title.text.trim().isEmpty
              ? 'Пакет документов'
              : _title.text.trim(),
          preset: _preset,
          password: _encryptZip ? _password.text.trim() : null,
          foldersByCategory: _zipFolders,
          onProgress: onProgress,
        );
        if (mounted) setState(() => _zipBytes = bytes);
      } else {
        final built = await controller.buildBundle(
          _docs,
          BundlePdfOptions(
            title: _title.text.trim().isEmpty
                ? 'Пакет документов'
                : _title.text.trim(),
            includeTitlePage: _includeTitle,
            includeToc: _includeToc,
            watermarkText: _watermark.text.trim(),
            prescriptionMode: _prescriptionMode,
            preset: _preset,
            redactions: widget.redactions,
            vaultLabel: 'DocRadar',
          ),
          onProgress: onProgress,
        );
        if (mounted) setState(() => _built = built);
      }
    } catch (e) {
      if (mounted)
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _building = false);
    }
  }

  Uint8List? get _outputBytes =>
      _mode == 'zip' ? _zipBytes : _built?.result.bytes;

  String _fileName() {
    final safe = _title.text.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final base = safe.isEmpty ? 'DocRadar_пакет' : safe;
    return _mode == 'zip' ? '$base.zip' : '$base.pdf';
  }

  Future<void> _save() async {
    final bytes = _outputBytes;
    if (bytes == null) return;
    final name = _fileName();
    final ok = await saveBytesInteractive(
      fileName: name,
      bytes: bytes,
      mimeType: _mode == 'zip' ? 'application/zip' : 'application/pdf',
      dialogTitle: _mode == 'zip'
          ? 'Сохранить ZIP-пакет'
          : 'Сохранить PDF-пакет',
    );
    if (!mounted) return;
    if (!ok) return;
    setState(
      () => _savedInfo =
          'Файл «$name» сохранён. Вне зашифрованного хранилища он не защищён — удалите его после отправки.',
    );
    try {
      final controller = AppScope.read(context);
      for (final v in _docs) {
        await controller.repo.patchDocument(
          v.id,
          const DocumentsCompanion(),
          auditEvent: 'exported',
          auditPayload: {
            'format': _mode == 'zip' ? 'bundle_zip' : 'bundle_pdf',
            'size': bytes.length,
          },
        );
      }
      await controller.refresh();
    } catch (_) {}
  }

  Future<void> _print() async {
    final bytes = _outputBytes;
    if (bytes == null || _mode != 'pdf') return;
    try {
      final name = _title.text.trim().isEmpty
          ? 'DocRadar пакет'
          : _title.text.trim();
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
    } catch (e) {
      if (mounted)
        showSnack(
          context,
          'Не удалось открыть диалог печати: ${e.toString().replaceFirst('Exception: ', '')}',
          error: true,
        );
    }
  }

  Future<void> _generatePassword() async {
    const alphabet =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    final rnd = math.Random.secure();
    final pwd = List.generate(
      16,
      (_) => alphabet[rnd.nextInt(alphabet.length)],
    ).join();
    _password.text = pwd;
    await ClipboardGuard.copy(pwd);
    if (mounted)
      showSnack(
        context,
        'Пароль сгенерирован и скопирован в буфер обмена. Передайте его получателю отдельно от архива.',
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalZones = widget.redactions.values.fold<int>(
      0,
      (s, m) => s + m.values.fold<int>(0, (a, l) => a + l.length),
    );
    final built = _built;
    final hasAttachments = _docs.any((d) => d.attachments.isNotEmpty);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660, maxHeight: 840),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 10, 10),
              child: Row(
                children: [
                  const SoftIcon(
                    icon: Icons.folder_zip_outlined,
                    color: DocRadarColors.trafficOverdue,
                    size: 40,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Экспорт пакета',
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          _docs.length == 1
                              ? '${_docs.first.title} · вложений: ${_docs.first.attachments.length}${_docs.first.doc.docType == 'prescription' ? ' · пунктов предписания: ${_docs.first.actionItems.length}' : ''}'
                              : 'Документов: ${_docs.length} · вложений: ${_docs.fold<int>(0, (s, d) => s + d.attachments.length)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть',
                    onPressed: _building
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: 'pdf',
                          icon: Icon(Icons.picture_as_pdf_rounded, size: 18),
                          label: Text('Единый PDF'),
                        ),
                        ButtonSegment(
                          value: 'zip',
                          icon: Icon(Icons.folder_zip_outlined, size: 18),
                          label: Text('Структурированный ZIP'),
                        ),
                      ],
                      selected: {_mode},
                      onSelectionChanged: _building
                          ? null
                          : (s) => setState(() {
                              _mode = s.first;
                              _error = null;
                            }),
                    ),
                    if (_presets.isNotEmpty || _docs.length > 1) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final p in _presets)
                            InputChip(
                              avatar: const Icon(
                                Icons.bookmark_rounded,
                                size: 15,
                              ),
                              label: Text(p.name),
                              onPressed: _building
                                  ? null
                                  : () => _applyPreset(p),
                              deleteIcon: const Icon(
                                Icons.close_rounded,
                                size: 15,
                              ),
                              onDeleted: _building
                                  ? null
                                  : () => _deletePreset(p),
                            ),
                          if (_docs.isNotEmpty)
                            ActionChip(
                              avatar: const Icon(
                                Icons.bookmark_add_outlined,
                                size: 15,
                              ),
                              label: const Text('Сохранить как пресет'),
                              onPressed: _building ? null : _savePreset,
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: _title,
                      decoration: const InputDecoration(
                        labelText: 'Заголовок пакета',
                        prefixIcon: Icon(Icons.title_rounded, size: 18),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_mode == 'pdf') ...[
                      TextField(
                        controller: _watermark,
                        decoration: const InputDecoration(
                          labelText: 'Водяной знак (необязательно)',
                          hintText: 'Например: КОПИЯ · ООО «Ромашка»',
                          prefixIcon: Icon(
                            Icons.branding_watermark_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Титульная страница'),
                        subtitle: const Text(
                          'Реквизиты документов, дата и статус светофора',
                        ),
                        value: _includeTitle,
                        onChanged: _building
                            ? null
                            : (v) => setState(() => _includeTitle = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Оглавление и закладки'),
                        subtitle: const Text(
                          'Навигация по документам, вложениям и пунктам предписания',
                        ),
                        value: _includeToc,
                        onChanged: _building
                            ? null
                            : (v) => setState(() => _includeToc = v),
                      ),
                      if (_docs.length == 1 &&
                          _docs.first.doc.docType == 'prescription')
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Режим предписания'),
                          subtitle: const Text(
                            'Титул с перечнем пунктов и отметками об исполнении',
                          ),
                          value: _prescriptionMode,
                          onChanged: _building
                              ? null
                              : (v) => setState(() => _prescriptionMode = v),
                        ),
                    ] else ...[
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Разложить по папкам категорий'),
                        subtitle: const Text(
                          'Имя файла: {номер}_{дата}_{категория}_{№ документа}.pdf + «Опись_пакета.xlsx»',
                        ),
                        value: _zipFolders,
                        onChanged: _building
                            ? null
                            : (v) => setState(() => _zipFolders = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Защитить архив паролем (AES-256)'),
                        subtitle: const Text(
                          'Без пароля ZIP не откроется. Пароль не сохраняется в приложении.',
                        ),
                        value: _encryptZip,
                        onChanged: _building
                            ? null
                            : (v) => setState(() => _encryptZip = v),
                      ),
                      if (_encryptZip)
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _password,
                                obscureText: true,
                                decoration: const InputDecoration(
                                  labelText: 'Пароль архива',
                                  prefixIcon: Icon(
                                    Icons.lock_outline_rounded,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: _building ? null : _generatePassword,
                              icon: const Icon(
                                Icons.auto_awesome_rounded,
                                size: 17,
                              ),
                              label: const Text('Сгенерировать'),
                            ),
                          ],
                        ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      'Качество и размер',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in CompressionPreset.values)
                          ChoiceChip(
                            label: Text(p.label),
                            selected: _preset == p,
                            onSelected: _building
                                ? null
                                : (_) => setState(() => _preset = p),
                          ),
                      ],
                    ),
                    if (_mode == 'pdf') ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color:
                              (totalZones > 0
                                      ? DocRadarColors.trafficOverdue
                                      : theme.colorScheme.primary)
                                  .withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              totalZones > 0
                                  ? Icons.visibility_off_rounded
                                  : Icons.verified_user_outlined,
                              size: 18,
                              color: totalZones > 0
                                  ? DocRadarColors.trafficOverdue
                                  : theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                totalZones > 0
                                    ? 'Безопасное вычёркивание: будет применено зон — $totalZones. Они выжигаются в пикселях, восстановить скрытый текст из PDF будет невозможно.'
                                    : 'Зоны вычёркивания не заданы. Их можно нарисовать во вкладке «Файлы» → «Безопасное вычёркивание».',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  height: 1.4,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      _mode == 'zip'
                          ? 'Каждый документ собирается в отдельный PDF с титульной страницей, в ZIP добавляется опись «Опись_пакета.xlsx». Расшифровка идёт во временной изолированной папке и очищается после сборки.'
                          : 'В PDF попадут только зашифрованные вложения, расшифрованные на время сборки в изолированной временной папке. Шрифты Roboto с кириллицей встроены в документ. Итоговый PDF сохраняется туда, куда вы укажете.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    if (_building) ...[
                      const SizedBox(height: 16),
                      Text(
                        _stage.isEmpty ? 'Сборка…' : _stage,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: _progress > 0 ? _progress.clamp(0, 1) : null,
                          minHeight: 6,
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.errorContainer.withValues(
                            alpha: 0.65,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: theme.colorScheme.onErrorContainer,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                    if (built != null || _zipBytes != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: DocRadarColors.trafficOk.withValues(
                            alpha: 0.1,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: DocRadarColors.trafficOk.withValues(
                              alpha: 0.35,
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: DocRadarColors.trafficOk,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _mode == 'zip'
                                      ? 'ZIP-архив готов'
                                      : 'PDF-пакет готов',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (_mode == 'zip' && _zipBytes != null)
                              Wrap(
                                spacing: 16,
                                runSpacing: 6,
                                children: [
                                  _stat(theme, 'Документов', '${_docs.length}'),
                                  _stat(
                                    theme,
                                    'Размер',
                                    formatBytes(_zipBytes!.length),
                                  ),
                                  _stat(
                                    theme,
                                    'Защита',
                                    _encryptZip ? 'AES-256' : 'нет',
                                  ),
                                ],
                              )
                            else if (built != null)
                              Wrap(
                                spacing: 16,
                                runSpacing: 6,
                                children: [
                                  _stat(
                                    theme,
                                    'Страниц',
                                    '${built.result.pageCount}',
                                  ),
                                  _stat(
                                    theme,
                                    'Размер',
                                    formatBytes(built.result.bytes.length),
                                  ),
                                  _stat(
                                    theme,
                                    'Качество',
                                    '${built.result.builtWithQuality}%',
                                  ),
                                  _stat(
                                    theme,
                                    'Исходный объём',
                                    formatBytes(built.estimatedSourceBytes),
                                  ),
                                  _stat(
                                    theme,
                                    'Растеризовано страниц',
                                    '${built.pagesRendered}',
                                  ),
                                ],
                              ),
                            if (built != null &&
                                built.result.outlineTitles.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                'Закладки: ${built.result.outlineTitles.take(6).join(' · ')}${built.result.outlineTitles.length > 6 ? '…' : ''}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (_savedInfo != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _savedInfo!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: DocRadarColors.trafficOk,
                          fontWeight: FontWeight.w700,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: _building
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('Закрыть'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _building || !hasAttachments ? null : _build,
                    icon: Icon(
                      built == null && _zipBytes == null
                          ? Icons.play_arrow_rounded
                          : Icons.refresh_rounded,
                      size: 18,
                    ),
                    label: Text(
                      _building
                          ? 'Сборка…'
                          : (built == null && _zipBytes == null
                                ? 'Собрать'
                                : 'Пересобрать'),
                    ),
                  ),
                  if (_mode == 'pdf')
                    OutlinedButton.icon(
                      onPressed: _building || built == null ? null : _print,
                      icon: const Icon(Icons.print_rounded, size: 18),
                      label: const Text('Печать'),
                    ),
                  FilledButton.icon(
                    onPressed: _building || _outputBytes == null ? null : _save,
                    icon: const Icon(Icons.save_alt_rounded, size: 18),
                    label: Text(
                      _mode == 'zip' ? 'Сохранить ZIP' : 'Сохранить PDF',
                    ),
                  ),
                ],
              ),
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
      Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      Text(
        value,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

// -----------------------------------------------------------------------------
// QR label dialog
// -----------------------------------------------------------------------------

class QrLabelDialog extends StatefulWidget {
  const QrLabelDialog({
    super.key,
    this.view,
    this.uri,
    this.title,
    this.subtitle,
    this.deadline,
    this.storageLocation,
  });
  final DocumentView? view;
  final String? uri;
  final String? title;
  final String? subtitle;
  final DateTime? deadline;
  final String? storageLocation;

  @override
  State<QrLabelDialog> createState() => _QrLabelDialogState();
}

class _QrLabelDialogState extends State<QrLabelDialog> {
  int _copies = 4;
  bool _busy = false;
  String? _message;
  bool _error = false;

  String get _uri =>
      widget.uri ??
      (widget.view != null ? 'docradar://doc/${widget.view!.id}' : '');
  String get _title => widget.title ?? widget.view?.title ?? '';
  String get _subtitle {
    if (widget.subtitle != null) return widget.subtitle!;
    final v = widget.view;
    if (v == null) return '';
    return [
      v.docTypeRu,
      if ((v.doc.docNumber ?? '').isNotEmpty) '№ ${v.doc.docNumber}',
      if ((v.doc.ownerName ?? '').trim().isNotEmpty) v.doc.ownerName!.trim(),
    ].join(' · ');
  }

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
        uri: _uri,
        title: _title,
        subtitle: _subtitle,
        deadline: widget.deadline ?? v?.effectiveDueDate,
        storageLocation:
            widget.storageLocation ?? v?.doc.physicalLocation ?? '',
        copies: _copies,
      );
      final safe = _title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final ok = await saveBytesInteractive(
        fileName: 'QR_$safe.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Сохранить лист QR-этикеток',
      );
      if (!mounted) return;
      setState(() {
        _error = !ok && false;
        _message = ok
            ? 'Лист из $_copies QR-этикеток сохранён в PDF (A4, с кириллицей). Распечатайте и наклейте на папку или оригинал.'
            : null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = true;
          _message =
              'Не удалось сформировать этикетки: ${e.toString().replaceFirst('Exception: ', '')}';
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
      title: Row(
        children: [
          const SoftIcon(icon: Icons.qr_code_2_rounded, size: 36),
          const SizedBox(width: 10),
          const Expanded(child: Text('QR-этикетка для папки')),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'QR-код ведёт на «$_title» по ссылке $_uri. Внутри кода нет содержимого документа — только идентификатор.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Text('Количество на листе A4: '),
                const Spacer(),
                IconButton.outlined(
                  tooltip: 'Меньше',
                  onPressed: _busy || _copies <= 1
                      ? null
                      : () => setState(() => _copies--),
                  icon: const Icon(Icons.remove_rounded, size: 18),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    '$_copies',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton.outlined(
                  tooltip: 'Больше',
                  onPressed: _busy || _copies >= 12
                      ? null
                      : () => setState(() => _copies++),
                  icon: const Icon(Icons.add_rounded, size: 18),
                ),
              ],
            ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(
                _message!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _error
                      ? theme.colorScheme.error
                      : DocRadarColors.trafficOk,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Закрыть'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _generate,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.qr_code_2_rounded, size: 18),
          label: Text(_busy ? 'Формирование…' : 'Сформировать и сохранить'),
        ),
      ],
    );
  }
}
