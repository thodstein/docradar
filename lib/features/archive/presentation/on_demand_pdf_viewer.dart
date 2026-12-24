import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../app/scope.dart';
import '../../../core/archive/on_demand/blob_cache_manager.dart';
import '../../../core/archive/on_demand/page_preview_service.dart';
import '../../../core/database/app_database.dart';

/// Android on-demand viewer: pages are fetched one at a time from the PC
/// (`GET /api/v1/blobs/{uuid}/page/{n}`) or rendered locally when the original
/// is already cached. The full original can be downloaded with progress and
/// resumed via Range on the transport layer.
class OnDemandPdfViewerScreen extends StatefulWidget {
  const OnDemandPdfViewerScreen({
    super.key,
    required this.attachmentId,
    this.initialPage = 0,
  });

  final String attachmentId;
  final int initialPage;

  @override
  State<OnDemandPdfViewerScreen> createState() =>
      _OnDemandPdfViewerScreenState();
}

class _OnDemandPdfViewerScreenState extends State<OnDemandPdfViewerScreen> {
  Attachment? _att;
  int _page = 0;
  Uint8List? _bytes;
  String? _source;
  String? _error;
  bool _loading = false;
  bool _downloading = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _page = widget.initialPage < 0 ? 0 : widget.initialPage;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final controller = AppScope.read(context);
    final att = await controller.attachmentById(widget.attachmentId);
    if (!mounted) return;
    setState(() => _att = att);
    if (att == null) {
      setState(() => _error = 'Вложение не найдено.');
      return;
    }
    await _loadPage(_page);
  }

  Future<void> _loadPage(int page) async {
    final controller = AppScope.read(context);
    final att = _att;
    if (att == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _page = page;
    });
    try {
      Uint8List? bytes;
      String? source;
      if (controller.repo.blobs.exists(att.blobUuid)) {
        bytes = await PagePreviewService.renderBlobPage(
          blobs: controller.repo.blobs,
          dek: controller.repo.dek,
          blobUuid: att.blobUuid,
          filename: att.originalFilename,
          mimeType: att.mimeType,
          pageIndex: page,
          dpi: 120,
          format: 'webp',
        );
        if (bytes != null && bytes.isNotEmpty) source = 'Локальный оригинал';
      }
      if (bytes == null || bytes.isEmpty) {
        bytes = await controller.blobCacheManager.fetchRemotePagePreview(
          att.id,
          page,
          dpi: 120,
        );
        source = controller.pcEndpoint.isOnline
            ? 'ПК: ${controller.pcEndpoint.transport.name.toUpperCase()}'
            : 'ПК (кэш)';
      }
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _source = source;
        _loading = false;
        if (bytes == null || bytes.isEmpty) {
          _error = 'Страница недоступна: ПК офлайн и оригинал не закэширован.';
        }
      });
    } on BlobCacheException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Не удалось открыть страницу: ${e.runtimeType}';
      });
    }
  }

  Future<void> _downloadOriginal() async {
    final att = _att;
    if (att == null || _downloading) return;
    final controller = AppScope.read(context);
    setState(() {
      _downloading = true;
      _progress = 0;
    });
    try {
      final plain = await controller.blobCacheManager.ensureOriginalAvailable(
        att.id,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p.clamp(0.0, 1.0));
        },
      );
      plain.fillRange(0, plain.length, 0);
      if (!mounted) return;
      try {
        final refreshed = await (controller.repo.db.select(
          controller.repo.db.attachments,
        )..where((t) => t.id.equals(att.id))).getSingleOrNull();
        if (refreshed != null) _att = refreshed;
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _progress = 1;
      });
      await _loadPage(_page);
    } on BlobCacheException catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = 'Ошибка загрузки оригинала: ${e.runtimeType}';
      });
    }
  }

  bool get _isPdf {
    final att = _att;
    if (att == null) return false;
    final lower = att.originalFilename.toLowerCase();
    return att.mimeType == 'application/pdf' || lower.endsWith('.pdf');
  }

  static String _mb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final att = _att;
    final maxPage = att == null
        ? 0
        : (att.pageCount > 0 ? att.pageCount : (_isPdf ? 1 : 1));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          att?.originalFilename ?? 'Просмотр вложения',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (att != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Text(
                  _mb(att.sizeBytes),
                  style: theme.textTheme.labelMedium,
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (att != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.5,
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                    Icons.cloud_outlined,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  Text(
                    _source ??
                        (att.isCachedLocally == 1
                            ? 'На устройстве (офлайн)'
                            : 'Оригинал на ПК (On-Demand)'),
                    style: theme.textTheme.labelMedium,
                  ),
                  if (_isPinnedDoc(controller, att))
                    const Chip(
                      avatar: Icon(Icons.push_pin_rounded, size: 14),
                      label: Text('Закреплён'),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
          Expanded(
            child: Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : _bytes != null
                  ? InteractiveViewer(
                      maxScale: 4,
                      child: Image.memory(
                        _bytes!,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.broken_image_outlined, size: 48),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 44,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _error ?? 'Страница ещё не загружена.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: () => _loadPage(_page),
                            icon: const Icon(Icons.refresh_rounded, size: 17),
                            label: const Text('Повторить'),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
          if (_error != null && _bytes != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Column(
                children: [
                  if (_downloading) ...[
                    LinearProgressIndicator(value: _progress),
                    const SizedBox(height: 6),
                    Text(
                      'Загрузка оригинала с ПК: ${(_progress * 100).round()}%',
                      style: theme.textTheme.labelSmall,
                    ),
                    const SizedBox(height: 6),
                  ],
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Предыдущая страница',
                        onPressed: _page > 0 && !_loading
                            ? () => _loadPage(_page - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text('Стр. ${_page + 1} / $maxPage'),
                      IconButton(
                        tooltip: 'Следующая страница',
                        onPressed: _page + 1 < maxPage && !_loading
                            ? () => _loadPage(_page + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                      const Spacer(),
                      if (att != null &&
                          (att.isCachedLocally != 1 ||
                              !controller.repo.blobs.exists(att.blobUuid)))
                        FilledButton.icon(
                          onPressed: _downloading ? null : _downloadOriginal,
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: Text(
                            'Скачать оригинал ${_isPdf ? 'PDF' : 'файл'} (${_mb(att.sizeBytes)})',
                          ),
                        )
                      else if (att != null)
                        const Chip(
                          avatar: Icon(Icons.offline_pin_rounded, size: 16),
                          label: Text('Оригинал доступен офлайн'),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static bool _isPinnedDoc(dynamic controller, Attachment att) {
    try {
      final v = controller.viewById(att.documentId);
      return v?.doc.isPinnedOffline == 1 || v?.doc.isLocked == 1;
    } catch (_) {
      return false;
    }
  }
}
