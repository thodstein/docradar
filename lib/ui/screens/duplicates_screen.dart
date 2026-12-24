import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/archive/deduplication_service.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/utils/dr_date.dart';
import '../../data/duplicate_models.dart';
import '../../data/models.dart';
import '../widgets/common.dart';

/// Duplicate Finder: exact file duplicates by SHA-256 and logical card
/// duplicates by document number + issue date (section 5.3 of the spec).
class DuplicatesScreen extends StatefulWidget {
  const DuplicatesScreen({super.key});

  @override
  State<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends State<DuplicatesScreen> {
  List<DuplicateFileGroup> _rawFiles = const [];
  List<DuplicateCardGroup> _rawCards = const [];
  bool _loading = true;
  bool _working = false;
  Object? _lastViews;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = AppScope.of(context);
    final viewSignature = controller.visibleViews
        .map((v) => '${v.id}:${v.doc.updatedAt}')
        .join('\u0000');
    final attachmentSignature = controller.visibleAttachments
        .map(
          (a) =>
              '${a.id}:${a.documentId}:${a.role}:${a.actionItemId}:${a.sortOrder}:${a.hlcUpdatedAt}:${a.ocrStatus}:${a.sha256Hash}',
        )
        .join('\u0001');
    final signature = '$viewSignature\u0002$attachmentSignature';
    if (_lastViews != signature) {
      _lastViews = signature;
      // ignore: discarded_futures
      _reload();
    }
  }

  Future<void> _reload() async {
    final controller = AppScope.read(context);
    try {
      final files = await controller.repo.duplicateFileGroups();
      final cards = await controller.repo.duplicateCardGroups();
      if (!mounted) return;
      setState(() {
        _rawFiles = files;
        _rawCards = cards;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _removeAttachment(String attachmentId, String docTitle) async {
    if (_working) return;
    final ok = await confirmAction(
      context,
      title: 'Удалить дубликат файла?',
      message:
          'Вложение будет удалено из документа «$docTitle». Если это единственный дубликат, оригинал в другом документе останется нетронутым.',
      confirmLabel: 'Удалить вложение',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    setState(() => _working = true);
    try {
      await controller.repo.removeAttachment(attachmentId);
      await controller.refresh();
      await _reload();
      if (mounted) showSnack(context, 'Дубликат вложения удалён.');
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось удалить вложение: $e', error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _trashCard(String documentId, String title) async {
    if (_working) return;
    final ok = await confirmAction(
      context,
      title: 'Переместить дубликат в корзину?',
      message:
          'Карточка «$title» будет перемещена в корзину (восстановление ${TrashPolicy.periodFor(AppScope.read(context).settings.trashRetentionDays)}).',
      confirmLabel: 'В корзину',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    setState(() => _working = true);
    try {
      await controller.repo.softDeleteDocument(documentId);
      await controller.refresh();
      await _reload();
      if (mounted) showSnack(context, 'Карточка перемещена в корзину.');
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось удалить карточку: $e', error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = AppScope.of(context);
    final visibleIds = controller.visibleViews.map((v) => v.id).toSet();
    final files = <DuplicateFileGroup>[];
    for (final g in _rawFiles) {
      final atts = g.attachments
          .where((a) => visibleIds.contains(a.documentId))
          .toList();
      if (atts.length < 2) continue;
      final views = <String, DocumentView>{};
      for (final a in atts) {
        final v = g.views[a.documentId];
        if (v != null) views[a.documentId] = v;
      }
      files.add(
        DuplicateFileGroup(sha256: g.sha256, attachments: atts, views: views),
      );
    }
    final cards = <DuplicateCardGroup>[];
    for (final g in _rawCards) {
      final vs = g.views.where((v) => visibleIds.contains(v.id)).toList();
      if (vs.length < 2) continue;
      cards.add(DuplicateCardGroup(key: g.key, views: vs));
    }
    final emptyCards = const DeduplicationService()
        .audit(views: controller.visibleViews)
        .emptyCards;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        final total = files.length + cards.length + emptyCards.length;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      title: 'Дубликаты',
                      subtitle: 'Точные копии файлов по SHA-256 и логические дубликаты карточек по номеру и дате выдачи. Лишние копии можно удалить, не затрагивая оригинал',
                      actions: [
                        OutlinedButton.icon(
                          onPressed: _loading || _working ? null : _reload,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Обновить'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 40),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (total == 0)
                      const SectionCard(
                        title: 'Дубликатов не найдено',
                        icon: Icons.verified_rounded,
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 10),
                          child: EmptyState(
                            icon: Icons.check_circle_outline_rounded,
                            title: 'Хранилище чистое',
                            message: 'Каждый файл и каждая карточка уникальны. При импорте новых файлов DocRadar сам предупредит о совпадении SHA-256 или реквизитов.',
                          ),
                        ),
                      )
                    else ...[
                      SectionCard(
                        title: 'Точные дубликаты файлов · ${files.length}',
                        subtitle: 'Одинаковый SHA-256 у активных вложений',
                        icon: Icons.file_copy_outlined,
                        child: files.isEmpty
                            ? Text(
                                'Точных дубликатов файлов нет.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              )
                            : Column(
                                children: [
                                  for (var i = 0; i < files.length; i++) ...[
                                    _FileGroupCard(
                                      group: files[i],
                                      working: _working,
                                      onOpen: (docId) =>
                                          context.go('/doc/$docId'),
                                      onDelete: _removeAttachment,
                                    ),
                                    if (i < files.length - 1)
                                      const SizedBox(height: 10),
                                  ],
                                ],
                              ),
                      ),
                      const SizedBox(height: 14),
                      SectionCard(
                        title:
                            'Логические дубликаты карточек · ${cards.length}',
                        subtitle:
                            'Совпадают непустой номер документа и дата выдачи',
                        icon: Icons.content_copy_rounded,
                        child: cards.isEmpty
                            ? Text(
                                'Логических дубликатов карточек нет.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              )
                            : Column(
                                children: [
                                  for (var i = 0; i < cards.length; i++) ...[
                                    _CardGroupCard(
                                      group: cards[i],
                                      working: _working,
                                      onOpen: (id) => context.go('/doc/$id'),
                                      onTrash: _trashCard,
                                    ),
                                    if (i < cards.length - 1)
                                      const SizedBox(height: 10),
                                  ],
                                ],
                              ),
                      ),
                      const SizedBox(height: 14),
                      SectionCard(
                        title: 'Пустые карточки · ${emptyCards.length}',
                        subtitle: 'Нет вложений, заметок и пунктов — можно удалить или дополнить',
                        icon: Icons.note_add_outlined,
                        child: emptyCards.isEmpty
                            ? Text(
                                'Пустых карточек нет.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              )
                            : Column(
                                children: [
                                  for (final c in emptyCards)
                                    ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      leading: const Icon(
                                        Icons.description_outlined,
                                        size: 18,
                                      ),
                                      title: Text(
                                        c.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: Text(
                                        'создана ${formatDateTime(DateTime.fromMillisecondsSinceEpoch(c.createdAt))}',
                                        style: theme.textTheme.labelSmall,
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: 'Открыть документ',
                                            onPressed: () => context.go(
                                              '/doc/${c.documentId}',
                                            ),
                                            icon: const Icon(
                                              Icons.open_in_new_rounded,
                                              size: 18,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'В корзину',
                                            onPressed: _working
                                                ? null
                                                : () => _trashCard(
                                                    c.documentId,
                                                    c.title,
                                                  ),
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 18,
                                            ),
                                          ),
                                        ],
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
          ],
        );
      },
    );
  }
}

class _FileGroupCard extends StatelessWidget {
  const _FileGroupCard({
    required this.group,
    required this.working,
    required this.onOpen,
    required this.onDelete,
  });
  final DuplicateFileGroup group;
  final bool working;
  final void Function(String docId) onOpen;
  final void Function(String attachmentId, String docTitle) onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.35,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Icon(
                  Icons.fingerprint_rounded,
                  size: 18,
                  color: DocRadarColors.petrol,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${group.attachments.first.originalFilename} · ${group.attachments.length} ${pluralRu(group.attachments.length, 'копия', 'копии', 'копий')}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${(group.attachments.first.sizeBytes / 1024).toStringAsFixed(1)} КБ · ${group.sha256.substring(0, 10)}…',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          for (final att in group.attachments)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              leading: const Icon(Icons.attach_file_rounded, size: 18),
              title: Text(
                group.views[att.documentId]?.title ?? 'Документ удалён',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '${att.role} · ${att.originalFilename}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Открыть документ',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => onOpen(att.documentId),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Удалить дубликат вложения',
                    visualDensity: VisualDensity.compact,
                    onPressed: working
                        ? null
                        : () => onDelete(
                            att.id,
                            group.views[att.documentId]?.title ??
                                att.originalFilename,
                          ),
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CardGroupCard extends StatelessWidget {
  const _CardGroupCard({
    required this.group,
    required this.working,
    required this.onOpen,
    required this.onTrash,
  });
  final DuplicateCardGroup group;
  final bool working;
  final void Function(String id) onOpen;
  final void Function(String id, String title) onTrash;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final first = group.views.first;
    final num = (first.doc.docNumber ?? '').trim();
    final issue = first.issueDate;
    final title = '№ $num${issue == null ? '' : ' от ${formatDate(issue)}'}';
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.35,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Icon(
                  Icons.content_copy_rounded,
                  size: 18,
                  color: DocRadarColors.petrol,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '${group.views.length} ${pluralRu(group.views.length, 'карточка', 'карточки', 'карточек')}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          for (final v in group.views)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              leading: Icon(
                Icons.description_outlined,
                size: 18,
                color: DocRadarColors.petrol,
              ),
              title: Text(
                v.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '${v.status.labelRu} · ${v.ownerLabel} · срок ${v.effectiveDueDate == null ? '—' : formatDate(v.effectiveDueDate!)} · файлов: ${v.attachments.length}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Открыть карточку',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => onOpen(v.id),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Переместить дубликат в корзину',
                    visualDensity: VisualDensity.compact,
                    onPressed: working ? null : () => onTrash(v.id, v.title),
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
