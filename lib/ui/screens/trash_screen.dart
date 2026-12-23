import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../widgets/common.dart';
import '../widgets/step_up_auth.dart';

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  bool _working = false;

  Future<void> _run(Future<String?> Function() action) async {
    if (_working) return;
    final controller = AppScope.read(context);
    setState(() => _working = true);
    try {
      final msg = await action();
      await controller.refresh();
      if (mounted && msg != null) showSnack(context, msg);
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось выполнить действие: $e', error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _restore(DocumentView v) async {
    final controller = AppScope.read(context);
    await _run(() async {
      await controller.repo.restoreDocument(v.id);
      return 'Документ «${v.title}» восстановлен.';
    });
  }

  Future<void> _purge(DocumentView v) async {
    final ok = await confirmAction(
      context,
      title: 'Удалить документ навсегда?',
      message:
          '«${v.title}» будет удалён безвозвратно вместе с ${v.attachments.length} ${pluralRu(v.attachments.length, 'файлом', 'файлами', 'файлами')}, пунктами и историей. Восстановить будет невозможно.',
      confirmLabel: 'Удалить навсегда',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    await _run(() async {
      await controller.repo.purgeDocument(v.id);
      return 'Документ удалён безвозвратно.';
    });
  }

  Future<void> _emptyTrash(List<DocumentView> items) async {
    if (items.isEmpty) return;
    final ok = await confirmAction(
      context,
      title: 'Очистить корзину?',
      message:
          'Все ${items.length} ${pluralRu(items.length, 'документ', 'документа', 'документов')} в корзине будут удалены безвозвратно вместе с файлами. Это действие нельзя отменить.',
      confirmLabel: 'Очистить корзину',
      destructive: true,
    );
    if (!ok || !mounted) return;
    if (items.length > 5) {
      final verified = await requestStepUp(
        context,
        reason:
            'Подтвердите личность для массового удаления более 5 документов',
        title: 'Массовое удаление',
        message:
            'Будет безвозвратно удалено документов: ${items.length}. Подтвердите биометрией или мастер-паролем.',
      );
      if (!verified || !mounted) return;
    }
    final controller = AppScope.read(context);
    await _run(() async {
      // Repository skips Legal Hold documents safely instead of aborting.
      final n = await controller.repo.emptyTrash();
      return 'Корзина очищена: удалено $n ${pluralRu(n, 'документ', 'документа', 'документов')}.';
    });
  }

  Future<void> _purgeExpired(List<DocumentView> expiredItems) async {
    expiredItems = expiredItems.where((v) => v.doc.isLocked != 1).toList();
    if (expiredItems.isEmpty) {
      if (mounted) {
        showSnack(context, 'Просроченных документов без Legal Hold нет.');
      }
      return;
    }
    if (expiredItems.length > 5) {
      final verified = await requestStepUp(
        context,
        reason:
            'Подтвердите личность для массового удаления более 5 документов',
        title: 'Массовое удаление',
        message:
            'Будет безвозвратно удалено просроченных документов: ${expiredItems.length}.',
      );
      if (!verified || !mounted) return;
    }
    final controller = AppScope.read(context);
    final retention = controller.settings.trashRetentionDays;
    await _run(() async {
      for (final v in expiredItems) {
        await controller.repo.purgeDocument(v.id);
      }
      final n = expiredItems.length;
      return n == 0
          ? 'Просроченных документов в корзине нет.'
          : 'Удалено безвозвратно: $n ${pluralRu(n, 'документ', 'документа', 'документов')} старше $retention дней.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = AppScope.of(context);
    final today = dateOnly(DateTime.now());
    final retention = controller.settings.trashRetentionDays;
    final items = [...controller.trashedViews]
      ..sort((a, b) => (b.doc.deletedAt ?? 0).compareTo(a.doc.deletedAt ?? 0));
    final expiredItems = items
        .where((v) => v.doc.isLocked != 1 && _isExpired(v, today, retention))
        .toList();
    final expired = expiredItems.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      title: 'Корзина',
                      subtitle: retention <= 0
                          ? 'Удалённые документы хранятся в зашифрованном виде бессрочно (автоочистка отключена в настройках)'
                          : 'Удалённые документы хранятся в зашифрованном виде и автоматически очищаются через $retention дней',
                      actions: [
                        OutlinedButton.icon(
                          onPressed: _working || items.isEmpty
                              ? null
                              : () => _emptyTrash(items),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: theme.colorScheme.error,
                          ),
                          icon: const Icon(
                            Icons.delete_sweep_outlined,
                            size: 18,
                          ),
                          label: const Text('Очистить корзину'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: items.isEmpty
                            ? DocRadarColors.trafficOk.withValues(alpha: 0.07)
                            : DocRadarColors.trafficNeutral.withValues(
                                alpha: 0.09,
                              ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color:
                              (items.isEmpty
                                      ? DocRadarColors.trafficOk
                                      : DocRadarColors.trafficNeutral)
                                  .withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          SoftIcon(
                            icon: items.isEmpty
                                ? Icons.check_circle_outline_rounded
                                : Icons.delete_outline_rounded,
                            color: items.isEmpty
                                ? DocRadarColors.trafficOk
                                : DocRadarColors.trafficNeutral,
                            size: 38,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  items.isEmpty
                                      ? 'Корзина пуста'
                                      : 'В корзине: ${items.length} ${pluralRu(items.length, 'документ', 'документа', 'документов')}${expired > 0 ? ' · срок хранения истёк: $expired' : ''}',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  items.isEmpty
                                      ? 'Удалённые документы появятся здесь. Восстановить документ можно, пока он в корзине.'
                                      : 'Восстановление возвращает документ в реестр вместе с файлами, пунктами и историей. Безвозвратное удаление стирает также зашифрованные файлы и уменьшает объём хранилища.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (expired > 0) ...[
                            const SizedBox(width: 8),
                            FilledButton.tonalIcon(
                              onPressed: _working
                                  ? null
                                  : () => _purgeExpired(expiredItems),
                              icon: const Icon(
                                Icons.auto_delete_outlined,
                                size: 18,
                              ),
                              label: Text('Очистить старые ($expired)'),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (items.isEmpty)
                      SectionCard(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: EmptyState(
                            icon: Icons.delete_outline_rounded,
                            title: 'Здесь пока пусто',
                            message: retention <= 0
                                ? 'Когда вы удалите документ, он сначала попадёт в корзину — его можно будет восстановить в любой момент.'
                                : 'Когда вы удалите документ, он сначала попадёт в корзину — его можно будет восстановить в течение $retention дней.',
                          ),
                        ),
                      )
                    else
                      SectionCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < items.length; i++) ...[
                              _TrashRow(
                                view: items[i],
                                today: today,
                                retentionDays: retention,
                                busy: _working,
                                onRestore: () => _restore(items[i]),
                                onPurge: () => _purge(items[i]),
                              ),
                              if (i < items.length - 1)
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
      },
    );
  }

  bool _isExpired(DocumentView v, DateTime today, int retentionDays) {
    final deletedAt = v.doc.deletedAt;
    if (deletedAt == null) return false;
    return TrashPolicy.isExpired(
      deletedAt,
      today,
      retentionDays: retentionDays,
    );
  }
}

class _TrashRow extends StatelessWidget {
  const _TrashRow({
    required this.view,
    required this.today,
    required this.retentionDays,
    required this.busy,
    required this.onRestore,
    required this.onPurge,
  });

  final DocumentView view;
  final DateTime today;
  final int retentionDays;
  final bool busy;
  final VoidCallback onRestore;
  final VoidCallback onPurge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final deletedAt = view.doc.deletedAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(view.doc.deletedAt!);
    final expiresAt = deletedAt == null || retentionDays <= 0
        ? null
        : dateOnly(deletedAt).add(Duration(days: retentionDays));
    final left = expiresAt == null ? null : expiresAt.difference(today).inDays;
    final expired = left != null && left <= 0;
    final color = expired
        ? DocRadarColors.trafficOverdue
        : (left != null && left <= 7
              ? DocRadarColors.trafficWarning
              : DocRadarColors.trafficNeutral);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          view.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 14.5,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          [
            view.docTypeRu,
            if ((view.doc.docNumber ?? '').isNotEmpty)
              '№ ${view.doc.docNumber}',
            if (view.ownerLabel != '-') view.ownerLabel,
            'файлов: ${view.attachments.length}',
            'пунктов: ${view.actionItems.where((a) => a.isDeleted == 0).length}',
          ].join(' · '),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (deletedAt != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.delete_outline_rounded,
                    size: 13,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'удалён ${formatDate(deletedAt)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            if (expiresAt != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  expired
                      ? 'срок хранения истёк — будет удалён при очистке'
                      : 'ещё ${pluralRu(left!, 'день', 'дня', 'дней')} до авт. удаления',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
    final icon = SoftIcon(
      icon: docTypeIconData(view.doc.docType),
      color: color,
      size: 40,
    );
    final actions = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        FilledButton.tonalIcon(
          onPressed: busy ? null : onRestore,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.restore_rounded, size: 17),
          label: const Text('Восстановить'),
        ),
        OutlinedButton.icon(
          onPressed: busy ? null : onPurge,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            visualDensity: VisualDensity.compact,
            foregroundColor: theme.colorScheme.error,
            side: BorderSide(
              color: theme.colorScheme.error.withValues(alpha: 0.4),
            ),
          ),
          icon: const Icon(Icons.delete_forever_outlined, size: 17),
          label: const Text('Навсегда'),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 560) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    icon,
                    const SizedBox(width: 12),
                    Expanded(child: details),
                  ],
                ),
                const SizedBox(height: 8),
                actions,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              icon,
              const SizedBox(width: 12),
              Expanded(child: details),
              const SizedBox(width: 8),
              actions,
            ],
          );
        },
      ),
    );
  }
}
