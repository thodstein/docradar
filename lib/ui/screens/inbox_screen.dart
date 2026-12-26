import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/database/app_database.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../../features/registry/import_wizard.dart';
import '../widgets/common.dart';
import '../widgets/duplicate_resolution_dialog.dart';
import '../widgets/pickers.dart';

class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  List<ImportItemResult> _results = const [];
  bool _dragOver = false;
  bool _dragDesktop = false;

  @override
  void initState() {
    super.initState();
    try {
      _dragDesktop =
          !kIsWeb &&
          (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
    } catch (_) {
      _dragDesktop = false;
    }
  }

  Future<void> _importPicked({required bool toInbox}) async {
    final controller = AppScope.read(context);
    if (controller.importing) return;
    PickedFiles? picked;
    try {
      picked = await pickFilesInteractive(
        dialogTitle: toInbox
            ? 'Выберите PDF или сканы для входящих'
            : 'Выберите файлы документа',
      );
      if (picked.files.isEmpty) return;
      final res = await controller.importFiles(
        picked.files,
        toInbox: toInbox,
        onDuplicate: ({
          required filename,
          required existingTitle,
          required existingFolderPath,
        }) async {
          if (!mounted) return DuplicateResolutionAction.skip;
          return showDuplicateResolutionDialog(
            context,
            filename: filename,
            existingTitle: existingTitle,
            existingFolderPath: existingFolderPath,
          );
        },
      );
      if (mounted) {
        setState(() => _results = [...res, ..._results]);
        final toOpen = res
            .where(
              (r) =>
                  r.status == 'open_existing' && r.existingDocumentId != null,
            )
            .firstOrNull;
        if (toOpen != null) {
          context.go('/doc/${toOpen.existingDocumentId}');
        }
      }
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось открыть файлы: $e', error: true);
    } finally {
      await picked?.disposeTemporary();
    }
  }

  Future<void> _importDropped(DropDoneDetails details) async {
    final controller = AppScope.read(context);
    if (controller.importing) return;
    final files = <File>[];
    final temp = <File>[];
    Future<void> collect(DropItem item) async {
      if (item is DropItemDirectory) {
        for (final child in item.children) {
          await collect(child);
        }
        return;
      }
      final path = item.path;
      if (path.isNotEmpty && File(path).existsSync()) {
        files.add(File(path));
      } else {
        try {
          final tmp = await writeScratchFile(
            item.name,
            await item.readAsBytes(),
          );
          files.add(tmp);
          temp.add(tmp);
        } catch (_) {}
      }
    }

    try {
      for (final f in details.files) {
        await collect(f);
      }
      if (files.isEmpty) return;
      final res = await controller.importFiles(
        files,
        toInbox: true,
        onDuplicate: ({
          required filename,
          required existingTitle,
          required existingFolderPath,
        }) async {
          if (!mounted) return DuplicateResolutionAction.skip;
          return showDuplicateResolutionDialog(
            context,
            filename: filename,
            existingTitle: existingTitle,
            existingFolderPath: existingFolderPath,
          );
        },
      );
      if (mounted) {
        setState(() => _results = [...res, ..._results]);
        final toOpen = res
            .where(
              (r) =>
                  r.status == 'open_existing' && r.existingDocumentId != null,
            )
            .firstOrNull;
        if (toOpen != null) {
          context.go('/doc/${toOpen.existingDocumentId}');
        }
      }
    } finally {
      for (final t in temp) {
        try {
          if (t.existsSync()) t.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> _process(String docId) async {
    final controller = AppScope.read(context);
    await controller.repo.markInboxProcessed(docId);
    await controller.refresh();
    if (mounted) showSnack(context, 'Документ перенесён в реестр.');
  }

  Future<void> _runPendingOcr() async {
    final controller = AppScope.read(context);
    final summary = await controller.runPendingOcrQueue();
    if (!mounted) return;
    showSnack(
      context,
      summary.messageRu,
      error: summary.failed > 0 || summary.unavailable > 0,
    );
  }

  Future<void> _delete(String docId, String title) async {
    final ok = await confirmAction(
      context,
      title: 'Удалить входящий?',
      message:
          'Документ «$title» будет перемещён в корзину. Его можно будет восстановить ${TrashPolicy.periodFor(AppScope.read(context).settings.trashRetentionDays)}.',
      confirmLabel: 'В корзину',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    await controller.repo.softDeleteDocument(docId);
    await controller.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final inbox = controller.inboxViews;
    final widget0 = LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        final content = ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      title: 'Входящие',
                      subtitle: 'Загрузите сканы, фото и PDF — DocRadar зашифрует их, проверит дубликаты и распознает реквизиты офлайн.',
                      actions: [
                        OutlinedButton.icon(
                          onPressed: () => context.go('/scan'),
                          icon: const Icon(
                            Icons.document_scanner_outlined,
                            size: 18,
                          ),
                          label: const Text('Сканер'),
                        ),
                        OutlinedButton.icon(
                          onPressed: controller.importing
                              ? null
                              : () => showDialog<void>(
                                  context: context,
                                  builder: (_) => const ImportWizardDialog(),
                                ),
                          icon: const Icon(
                            Icons.table_chart_outlined,
                            size: 18,
                          ),
                          label: const Text('Импорт таблицы'),
                        ),
                        OutlinedButton.icon(
                          onPressed: controller.importing
                              ? null
                              : () => _importPicked(toInbox: false),
                          icon: const Icon(Icons.note_add_outlined, size: 18),
                          label: const Text('Сразу в реестр'),
                        ),
                        FilledButton.icon(
                          onPressed: controller.importing
                              ? null
                              : () => _importPicked(toInbox: true),
                          icon: const Icon(
                            Icons.file_upload_outlined,
                            size: 18,
                          ),
                          label: Text(
                            controller.importing
                                ? 'Обработка…'
                                : 'Загрузить файлы',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 26,
                      ),
                      decoration: BoxDecoration(
                        color: _dragOver
                            ? theme.colorScheme.primary.withValues(alpha: 0.12)
                            : theme.colorScheme.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _dragOver
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outlineVariant,
                          width: _dragOver ? 2 : 1,
                          style: _dragOver
                              ? BorderStyle.solid
                              : BorderStyle.none,
                        ),
                      ),
                      child: Column(
                        children: [
                          Container(
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary.withValues(
                                alpha: 0.1,
                              ),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              controller.importing
                                  ? Icons.hourglass_top_rounded
                                  : Icons.cloud_upload_outlined,
                              size: 28,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            controller.importing
                                ? (controller.busyLabel.isEmpty
                                      ? 'Обработка файлов…'
                                      : controller.busyLabel)
                                : _dragDesktop
                                ? 'Перетащите файлы сюда или нажмите «Загрузить файлы»'
                                : 'Нажмите «Загрузить файлы», чтобы выбрать PDF или сканы',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'PDF · JPG · PNG · WEBP · HEIC. Файлы шифруются AES-256-GCM (блоками по 64 КиБ) и сохраняются только в зашифрованном виде. Дубликаты определяются по SHA-256.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                          if (controller.importing) ...[
                            const SizedBox(height: 14),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 460),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: LinearProgressIndicator(
                                  value: controller.progress > 0
                                      ? controller.progress.clamp(0, 1)
                                      : null,
                                  minHeight: 6,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              _engineChip(theme, controller.ocrEngineAvailable),
                              _infoChip(
                                theme,
                                Icons.lock_outline_rounded,
                                'Шифрование при загрузке',
                              ),
                              _infoChip(
                                theme,
                                Icons.content_copy_rounded,
                                'Проверка дубликатов',
                              ),
                              _infoChip(
                                theme,
                                Icons.document_scanner_outlined,
                                'Офлайн OCR ${controller.settings.ocrLanguage}',
                              ),
                            ],
                          ),
                          if (controller.pendingOcrAttachments.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: controller.busy
                                  ? null
                                  : _runPendingOcr,
                              icon: const Icon(
                                Icons.playlist_play_rounded,
                                size: 17,
                              ),
                              label: Text(
                                'Распознать ожидающие (${controller.pendingOcrAttachments.length})',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (_results.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      SectionCard(
                        title: 'Результаты загрузки',
                        subtitle: 'Новые файлы и обнаруженные дубликаты',
                        icon: Icons.fact_check_outlined,
                        trailing: TextButton(
                          onPressed: () => setState(() => _results = const []),
                          child: const Text('Скрыть'),
                        ),
                        child: Column(
                          children: [
                            for (final r in _results)
                              _ImportResultTile(
                                result: r,
                                onOpen: (id) => context.go('/doc/$id'),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    SectionCard(
                      title: 'Ожидают разбора · ${inbox.length}',
                      subtitle: inbox.isEmpty ? 'Все входящие обработаны' : 'Проверьте распознанные поля и перенесите документ в реестр',
                      icon: Icons.inbox_rounded,
                      trailing: inbox.isEmpty
                          ? null
                          : TextButton(
                              onPressed: () => context.go('/registry'),
                              child: const Text('Открыть реестр'),
                            ),
                      child: inbox.isEmpty
                          ? const EmptyState(
                              icon: Icons.inbox_outlined,
                              title: 'Входящие пусты',
                              message: 'Загруженные файлы появятся здесь. После распознавания реквизитов документ можно перенести в реестр одним нажатием.',
                            )
                          : Column(
                              children: [
                                for (var i = 0; i < inbox.length; i++) ...[
                                  _InboxRow(
                                    view: inbox[i],
                                    onOpen: () =>
                                        context.go('/doc/${inbox[i].id}'),
                                    onEdit: () => context.go(
                                      '/doc/${inbox[i].id}?tab=card',
                                    ),
                                    onProcess: () => _process(inbox[i].id),
                                    onDelete: () =>
                                        _delete(inbox[i].id, inbox[i].title),
                                  ),
                                  if (i < inbox.length - 1)
                                    const Divider(height: 1),
                                ],
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );

        if (!_dragDesktop) return content;
        return DropTarget(
          onDragEntered: (_) => setState(() => _dragOver = true),
          onDragExited: (_) => setState(() => _dragOver = false),
          onDragDone: (details) {
            setState(() => _dragOver = false);
            _importDropped(details);
          },
          child: content,
        );
      },
    );
    return widget0;
  }

  Widget _engineChip(ThemeData theme, bool available) {
    final color = available
        ? DocRadarColors.trafficOk
        : DocRadarColors.trafficWarning;
    final fg = trafficForegroundColor(color, theme.brightness);
    final text = available
        ? 'Движок OCR готов'
        : 'Tesseract не найден: PDF-текст и ручной ввод';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            available ? Icons.check_circle_rounded : Icons.info_outline_rounded,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 5),
          Text(
            text,
            style: theme.textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoChip(ThemeData theme, IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(
        color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 5),
        Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _ImportResultTile extends StatelessWidget {
  const _ImportResultTile({required this.result, required this.onOpen});
  final ImportItemResult result;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = result;
    final isDup = r.status == 'duplicate';
    final isFailed = r.status == 'failed';
    final isCancelled = r.status == 'cancelled';
    final color = isFailed
        ? theme.colorScheme.error
        : (isCancelled
              ? DocRadarColors.trafficNeutral
              : (isDup
                    ? DocRadarColors.trafficWarning
                    : ((r.qualityScore != null && r.qualityScore! < 40)
                          ? DocRadarColors.trafficWarning
                          : DocRadarColors.trafficOk)));
    final icon = isFailed
        ? Icons.error_outline_rounded
        : (isCancelled
              ? Icons.cancel_outlined
              : (isDup
                    ? Icons.content_copy_rounded
                    : Icons.check_circle_outline_rounded));
    final title = isFailed
        ? 'Ошибка'
        : (isCancelled ? 'Отменён' : (isDup ? 'Дубликат' : 'Импортирован'));
    final titleFg = isFailed
        ? color
        : trafficForegroundColor(color, theme.brightness);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                r.filename,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: theme.textTheme.labelSmall?.copyWith(
                color: titleFg,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          r.message,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.35,
          ),
        ),
        if (r.qualityScore != null && !isDup && !isFailed && !isCancelled) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 120,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: r.qualityScore! / 100,
                    minHeight: 5,
                    color: color,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ),
              Text(
                'Качество OCR: ${r.qualityScore}%',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
        if (r.suggestions != null && r.suggestions!.chips.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final chip in r.suggestions!.chips.take(8))
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${chip.label}: ${chip.displayValue ?? chip.value}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
    final action = r.documentId != null
        ? FilledButton.tonalIcon(
            onPressed: () => onOpen(r.documentId!),
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('Открыть'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              visualDensity: VisualDensity.compact,
            ),
          )
        : (r.existingDocumentId != null
              ? OutlinedButton.icon(
                  onPressed: () => onOpen(r.existingDocumentId!),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('К дубликату'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                )
              : null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 520;
          final body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              info,
              if (narrow && action != null) ...[
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: action),
              ],
            ],
          );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SoftIcon(icon: icon, color: color, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: narrow
                    ? body
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: info),
                          if (action != null) ...[
                            const SizedBox(width: 8),
                            action,
                          ],
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _InboxRow extends StatelessWidget {
  const _InboxRow({
    required this.view,
    required this.onOpen,
    required this.onEdit,
    required this.onProcess,
    required this.onDelete,
  });
  final DocumentView view;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onProcess;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = view;
    final atts = v.attachments;
    final firstAtt = atts.isEmpty ? null : atts.first;
    final ocrStatus = _aggregateOcrStatus(atts);
    final ocr = _ocrLabel(ocrStatus);
    final quality = atts
        .map((a) => a.ocrQualityScore)
        .whereType<int>()
        .fold<int?>(null, (min, q) => min == null || q < min ? q : min);
    final due = v.effectiveDueDate;
    final dueFg = trafficForegroundColor(
      DocRadarColors.trafficInProgress,
      theme.brightness,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SoftIcon(
                icon: Icons.description_outlined,
                color: theme.colorScheme.primary,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: onOpen,
                      child: Text(
                        v.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          firstAtt?.originalFilename ?? 'без файла',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (firstAtt != null)
                          Text(
                            formatBytes(firstAtt.sizeBytes),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        _ocrBadge(theme, ocr, quality),
                        if (due != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: DocRadarColors.trafficInProgress
                                  .withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Срок: ${formatDate(due)} · ${daysLeftRu(v.daysLeft)}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: dueFg,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if ((v.doc.docNumber ?? '').isNotEmpty)
                          Text(
                            '№ ${v.doc.docNumber}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(status: v.status, compact: true),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              OutlinedButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_note_rounded, size: 17),
                label: const Text('Проверить поля'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              OutlinedButton.icon(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: const Text('В корзину'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              FilledButton.icon(
                onPressed: onProcess,
                icon: const Icon(Icons.done_all_rounded, size: 17),
                label: const Text('В реестр'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _aggregateOcrStatus(List<Attachment> atts) {
    if (atts.isEmpty) return 'pending';
    final statuses = atts.map((a) => a.ocrStatus).toList();
    if (statuses.every((s) => s == 'done' || s == 'low_quality')) {
      return statuses.contains('low_quality') ? 'low_quality' : 'done';
    }
    if (statuses.any((s) => s == 'failed')) return 'failed';
    if (statuses.any((s) => s == 'unavailable')) return 'unavailable';
    if (statuses.any((s) => s == 'low_quality')) return 'low_quality';
    if (statuses.any((s) => s == 'empty')) return 'empty';
    if (statuses.any((s) => s == 'done') &&
        statuses.any((s) => s == 'pending' || s == 'cancelled')) {
      return 'partial';
    }
    if (statuses.any((s) => s == 'cancelled')) return 'cancelled';
    return 'pending';
  }

  ({String label, Color color, IconData icon}) _ocrLabel(String status) {
    switch (status) {
      case 'done':
        return (
          label: 'OCR выполнен',
          color: DocRadarColors.trafficOk,
          icon: Icons.document_scanner_rounded,
        );
      case 'partial':
        return (
          label: 'OCR готов частично',
          color: DocRadarColors.trafficWarning,
          icon: Icons.hourglass_bottom_rounded,
        );
      case 'low_quality':
        return (
          label: 'Низкое качество скана',
          color: DocRadarColors.trafficWarning,
          icon: Icons.warning_amber_rounded,
        );
      case 'empty':
        return (
          label: 'Текст не найден',
          color: DocRadarColors.trafficWarning,
          icon: Icons.text_fields_rounded,
        );
      case 'unavailable':
        return (
          label: 'OCR недоступен — заполните вручную',
          color: DocRadarColors.trafficWarning,
          icon: Icons.info_outline_rounded,
        );
      case 'failed':
        return (
          label: 'Ошибка OCR',
          color: DocRadarColors.trafficOverdue,
          icon: Icons.error_outline_rounded,
        );
      case 'cancelled':
        return (
          label: 'OCR отменён',
          color: DocRadarColors.trafficNeutral,
          icon: Icons.cancel_outlined,
        );
      default:
        return (
          label: 'Ожидает распознавания',
          color: DocRadarColors.trafficNeutral,
          icon: Icons.hourglass_empty_rounded,
        );
    }
  }

  Widget _ocrBadge(
    ThemeData theme,
    ({String label, Color color, IconData icon}) info,
    int? quality,
  ) {
    final fg = trafficForegroundColor(info.color, theme.brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: info.color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(info.icon, size: 12, color: info.color),
          const SizedBox(width: 4),
          Text(
            quality != null && quality > 0
                ? '${info.label} · $quality%'
                : info.label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Import wizard (XLSX / CSV → registry)
// -----------------------------------------------------------------------------

/// Opens the XLSX / CSV import wizard (used from the Inbox and from the
/// command palette).
Future<void> showImportWizardDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const ImportWizardDialog(),
  );
}

class ImportWizardDialog extends StatefulWidget {
  const ImportWizardDialog();

  @override
  State<ImportWizardDialog> createState() => ImportWizardDialogState();
}

class ImportWizardDialogState extends State<ImportWizardDialog> {
  String? _fileName;
  ImportTable? _table;
  Map<String, String> _mapping = const {};
  ImportPreview? _preview;
  String? _error;
  bool _busy = false;
  int? _created;
  String? _resultMessage;

  Future<void> _pickFile() async {
    setState(() {
      _error = null;
      _resultMessage = null;
    });
    try {
      final res = await pickAndReadFile(
        dialogTitle: 'Выберите таблицу XLSX или CSV',
        allowedExtensions: const ['xlsx', 'csv', 'txt'],
      );
      if (res == null || !mounted) return;
      final table = ImportWizardParser.parseBytes(res.$2, res.$1);
      if (table.headers.isEmpty || table.rows.isEmpty) {
        setState(() {
          _fileName = res.$1;
          _table = null;
          _preview = null;
          _error =
              'В файле «${res.$1}» не найдено данных. Проверьте, что первая строка содержит заголовки столбцов.';
        });
        return;
      }
      final mapping = ImportWizardParser.autoMap(table.headers);
      setState(() {
        _fileName = res.$1;
        _table = table;
        _mapping = mapping;
        _preview = ImportWizardParser.buildPreview(table, mapping);
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _table = null;
          _preview = null;
          _error = 'Не удалось разобрать файл: $e';
        });
      }
    }
  }

  void _setMapping(String field, String? header) {
    final table = _table;
    if (table == null) return;
    final next = {..._mapping};
    if (header == null) {
      next.remove(field);
    } else {
      next[field] = header;
    }
    setState(() {
      _mapping = next;
      _preview = ImportWizardParser.buildPreview(table, next);
    });
  }

  Future<void> _apply() async {
    final preview = _preview;
    if (preview == null || preview.validCount == 0) return;
    final controller = AppScope.read(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await controller.applyImportPreview(preview);
      if (!mounted) return;
      setState(() {
        _created = created;
        _resultMessage =
            'Импортировано документов: $created. Строк с ошибками пропущено: ${preview.errorCount}.';
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Ошибка импорта: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final table = _table;
    final preview = _preview;
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900, maxHeight: 800),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 10, 10),
              child: Row(
                children: [
                  const SoftIcon(icon: Icons.table_chart_outlined, size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Импорт таблицы в реестр',
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          _fileName == null
                              ? 'XLSX или CSV · сопоставление столбцов и проверка дат'
                              : '$_fileName${table != null ? ' · строк: ${table.rows.length}' : ''}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть',
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: _created != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SoftIcon(
                              icon: Icons.check_rounded,
                              color: DocRadarColors.trafficOk,
                              size: 64,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Импорт завершён',
                              style: theme.textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _resultMessage ?? '',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 20),
                            FilledButton.icon(
                              onPressed: () {
                                Navigator.of(context).pop();
                                context.go('/registry');
                              },
                              icon: const Icon(
                                Icons.inventory_2_outlined,
                                size: 18,
                              ),
                              label: const Text('Открыть реестр'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(22, 16, 22, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: _busy ? null : _pickFile,
                                icon: const Icon(
                                  Icons.upload_file_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  table == null
                                      ? 'Выбрать XLSX / CSV'
                                      : 'Выбрать другой файл',
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Поддерживаются .xlsx и .csv (разделитель ; или ,). Даты понимаются в формате ДД.ММ.ГГГГ.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.errorContainer
                                    .withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: theme.colorScheme.onErrorContainer,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                          if (table != null && preview != null) ...[
                            const SizedBox(height: 18),
                            Text(
                              'Сопоставление столбцов',
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Укажите, какой столбец файла соответствует полю карточки. Автосопоставление выполнено по названиям заголовков.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 12),
                            LayoutBuilder(
                              builder: (context, c) {
                                final cols = c.maxWidth >= 700 ? 2 : 1;
                                final w = (c.maxWidth - (cols - 1) * 12) / cols;
                                return Wrap(
                                  spacing: 12,
                                  runSpacing: 10,
                                  children: [
                                    for (final e in importTargetFields.entries)
                                      SizedBox(
                                        width: w,
                                        child: InputDecorator(
                                          decoration: InputDecoration(
                                            labelText: e.value,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 4,
                                                ),
                                          ),
                                          child: DropdownButtonHideUnderline(
                                            child: DropdownButton<String?>(
                                              value: _mapping[e.key],
                                              isExpanded: true,
                                              isDense: true,
                                              hint: Text(
                                                'Не импортировать',
                                                style: TextStyle(
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                              ),
                                              items: [
                                                DropdownMenuItem<String?>(
                                                  value: null,
                                                  child: Text(
                                                    'Не импортировать',
                                                    style: TextStyle(
                                                      color: theme
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                                for (final h
                                                    in table.headers.where(
                                                      (h) =>
                                                          h.trim().isNotEmpty,
                                                    ))
                                                  DropdownMenuItem<String?>(
                                                    value: h,
                                                    child: Text(
                                                      h,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                              ],
                                              onChanged: (v) =>
                                                  _setMapping(e.key, v),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 18),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Предпросмотр',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                ),
                                _countPill(
                                  theme,
                                  'Корректных: ${preview.validCount}',
                                  DocRadarColors.trafficOk,
                                ),
                                const SizedBox(width: 6),
                                _countPill(
                                  theme,
                                  'С ошибками: ${preview.errorCount}',
                                  preview.errorCount > 0
                                      ? DocRadarColors.trafficWarning
                                      : DocRadarColors.trafficNeutral,
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant,
                                ),
                              ),
                              child: Column(
                                children: [
                                  for (final row in preview.rows.take(12))
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 9,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          SizedBox(
                                            width: 34,
                                            child: Text(
                                              '${row.rowNumber}',
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                    color: theme
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  (row.data['title'] ?? '')
                                                          .trim()
                                                          .isEmpty
                                                      ? '— без названия —'
                                                      : row.data['title']!
                                                            .trim(),
                                                  style: theme
                                                      .textTheme
                                                      .bodyMedium
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                                const SizedBox(height: 2),
                                                Wrap(
                                                  spacing: 10,
                                                  runSpacing: 2,
                                                  children: [
                                                    if ((row.data['doc_number'] ??
                                                            '')
                                                        .isNotEmpty)
                                                      Text(
                                                        '№ ${row.data['doc_number']}',
                                                        style: theme
                                                            .textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                              color: theme
                                                                  .colorScheme
                                                                  .onSurfaceVariant,
                                                            ),
                                                      ),
                                                    if (row.issueDate != null)
                                                      Text(
                                                        'выдан ${formatDate(row.issueDate)}',
                                                        style: theme
                                                            .textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                              color: theme
                                                                  .colorScheme
                                                                  .onSurfaceVariant,
                                                            ),
                                                      ),
                                                    if (row.dueDate != null)
                                                      Text(
                                                        'срок ${formatDate(row.dueDate)}',
                                                        style: theme
                                                            .textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                              color: theme
                                                                  .colorScheme
                                                                  .onSurfaceVariant,
                                                            ),
                                                      ),
                                                    if ((row.data['owner_name'] ??
                                                            '')
                                                        .isNotEmpty)
                                                      Text(
                                                        row.data['owner_name']!,
                                                        style: theme
                                                            .textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                              color: theme
                                                                  .colorScheme
                                                                  .onSurfaceVariant,
                                                            ),
                                                      ),
                                                  ],
                                                ),
                                                for (final err in row.errors)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                          top: 3,
                                                        ),
                                                    child: Text(
                                                      '• $err',
                                                      style: theme
                                                          .textTheme
                                                          .labelSmall
                                                          ?.copyWith(
                                                            color: theme
                                                                .colorScheme
                                                                .error,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          Icon(
                                            row.hasErrors
                                                ? Icons.error_outline_rounded
                                                : Icons
                                                      .check_circle_outline_rounded,
                                            size: 18,
                                            color: row.hasErrors
                                                ? theme.colorScheme.error
                                                : DocRadarColors.trafficOk,
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (preview.rows.length > 12)
                                    Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Text(
                                        'Показаны первые 12 строк из ${preview.rows.length}.',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
            if (_created == null) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        preview == null
                            ? 'Выберите файл для импорта'
                            : 'Будет создано карточек: ${preview.validCount}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Отмена'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed:
                          _busy || preview == null || preview.validCount == 0
                          ? null
                          : _apply,
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_done_rounded, size: 18),
                      label: Text(_busy ? 'Импорт…' : 'Импортировать'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _countPill(ThemeData theme, String text, Color color) {
    final fg = trafficForegroundColor(color, theme.brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: fg,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
