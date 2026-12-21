import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../widgets/common.dart';
import '../widgets/new_document_dialog.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  Future<void> _newDocument(BuildContext context) async {
    final view = await showNewDocumentDialog(context);
    if (view != null && context.mounted) {
      showSnack(context, 'Документ «${view.title}» создан.');
      context.go('/doc/${view.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final repo = controller.repo;
    final views = controller.activeViews;
    final counts = repo.statusCounts(views);
    final overdue = counts[TrafficStatus.overdue] ?? 0;
    final critical = counts[TrafficStatus.critical] ?? 0;
    final warning = counts[TrafficStatus.warning] ?? 0;
    final inProgress = counts[TrafficStatus.inProgress] ?? 0;
    final ok = counts[TrafficStatus.ok] ?? 0;
    final done = counts[TrafficStatus.done] ?? 0;
    final today = repo.today;
    final urgent = views.where((v) => v.status == TrafficStatus.overdue || v.status == TrafficStatus.critical || v.status == TrafficStatus.warning || v.status == TrafficStatus.inProgress).toList();
    final upcoming = views.where((v) => v.effectiveDueDate != null && v.status != TrafficStatus.done && v.status != TrafficStatus.archived).toList()
      ..sort((a, b) => a.status == TrafficStatus.overdue && b.status != TrafficStatus.overdue ? -1 : (b.status == TrafficStatus.overdue && a.status != TrafficStatus.overdue ? 1 : a.effectiveDueDate!.compareTo(b.effectiveDueDate!)));
    final totalBudget = views.where((v) => v.status != TrafficStatus.done && v.status != TrafficStatus.archived).fold<double>(0, (s, v) => s + (v.doc.estimatedCost ?? 0));

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final pad = wide ? 28.0 : 16.0;
      final tileWidth = wide ? (constraints.maxWidth - pad * 2 - 48 - 48) / 4 : (constraints.maxWidth - pad * 2 - 12) / 2;
      return RefreshIndicator(
        onRefresh: () => controller.refresh(),
        child: ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      title: 'Обзор',
                      subtitle: '${formatDateLongRu(today)} · ${controller.device.name}',
                      actions: [
                        OutlinedButton.icon(onPressed: () => _newDocument(context), icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Новый документ')),
                        FilledButton.icon(onPressed: () => context.go('/inbox'), icon: const Icon(Icons.file_upload_outlined, size: 18), label: const Text('Загрузить файлы')),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _HeroBanner(overdue: overdue, critical: critical, warning: warning, inbox: controller.inboxViews.length, total: views.length, onInbox: () => context.go('/inbox')),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(width: tileWidth, child: MetricTile(label: 'Просрочено', value: '$overdue', icon: Icons.error_rounded, color: DocRadarColors.trafficOverdue, caption: overdue > 0 ? 'Требуется немедленно' : 'Просрочек нет', onTap: () => context.go('/registry?filter=overdue'))),
                        SizedBox(width: tileWidth, child: MetricTile(label: 'Критично', value: '$critical', icon: Icons.local_fire_department_rounded, color: DocRadarColors.trafficCritical, caption: 'Порог близко', onTap: () => context.go('/registry?filter=critical'))),
                        SizedBox(width: tileWidth, child: MetricTile(label: 'Внимание', value: '$warning', icon: Icons.warning_amber_rounded, color: DocRadarColors.trafficWarning, caption: 'Скоро срок', onTap: () => context.go('/registry?filter=warning'))),
                        SizedBox(width: tileWidth, child: MetricTile(label: 'В работе', value: '$inProgress', icon: Icons.hourglass_top_rounded, color: DocRadarColors.trafficInProgress, caption: 'Отмечено вами', onTap: () => context.go('/registry?filter=in_progress'))),
                      ],
                    ),
                    const SizedBox(height: 16),
                    AdaptiveTwoPane(
                      breakpoint: 1040,
                      leftFlex: 5,
                      rightFlex: 6,
                      left: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SectionCard(
                            title: 'Структура сроков',
                            subtitle: 'Активные документы реестра',
                            icon: Icons.donut_large_rounded,
                            child: counts.values.every((c) => c == 0)
                                ? const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: EmptyState(icon: Icons.traffic_rounded, title: 'Пока нет документов', message: 'Загрузите сканы или создайте первую карточку — светофор сам рассчитает сроки.'))
                                : _StatusDonut(counts: counts, total: views.length),
                          ),
                          const SizedBox(height: 16),
                          SectionCard(
                            title: 'Быстрые действия',
                            icon: Icons.bolt_rounded,
                            child: Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                _QuickAction(icon: Icons.inbox_rounded, label: 'Разобрать входящие${controller.inboxViews.isEmpty ? '' : ' (${controller.inboxViews.length})'}', onTap: () => context.go('/inbox')),
                                _QuickAction(icon: Icons.rule_folder_rounded, label: 'Досье и комплектность', onTap: () => context.go('/dossiers')),
                                _QuickAction(icon: Icons.insert_chart_rounded, label: 'Отчёты XLSX / PDF / ICS', onTap: () => context.go('/reports')),
                                _QuickAction(icon: Icons.sync_rounded, label: 'Синхронизация с телефоном', onTap: () => context.go('/sync')),
                                _QuickAction(icon: Icons.settings_backup_restore_rounded, label: 'Резервные копии', onTap: () => context.go('/settings')),
                                _QuickAction(icon: Icons.lock_rounded, label: 'Panic Lock сейчас', onTap: controller.panicLock, danger: true),
                              ],
                            ),
                          ),
                        ],
                      ),
                      right: SectionCard(
                        title: 'Ближайшие сроки',
                        subtitle: urgent.isEmpty ? 'Нет срочных задач — всё под контролем' : '${urgent.length} ${pluralRu(urgent.length, 'документ требует', 'документа требуют', 'документов требуют')} внимания',
                        icon: Icons.schedule_rounded,
                        trailing: upcoming.isEmpty ? null : TextButton(onPressed: () => context.go('/registry'), child: const Text('Весь реестр')),
                        child: upcoming.isEmpty
                            ? const EmptyState(icon: Icons.event_available_rounded, title: 'Сроки не назначены', message: 'Укажите дату срока в карточке документа, и он появится в этом списке.')
                            : Column(
                                children: [
                                  for (final v in upcoming.take(8)) ...[
                                    _DeadlineRow(view: v, onTap: () => context.go('/doc/${v.id}')),
                                    if (v != upcoming.take(8).last) const Divider(height: 1),
                                  ],
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _MiniStat(icon: Icons.verified_rounded, label: 'В норме', value: '$ok', color: DocRadarColors.trafficOk),
                        _MiniStat(icon: Icons.task_alt_rounded, label: 'Исполнено', value: '$done', color: DocRadarColors.trafficNeutral),
                        _MiniStat(icon: Icons.payments_outlined, label: 'Оценочная стоимость активных', value: formatMoney(totalBudget), color: DocRadarColors.petrol),
                        _MiniStat(icon: Icons.notifications_active_outlined, label: 'Напоминаний запланировано', value: '${controller.notificationsScheduled}', color: DocRadarColors.petrol),
                      ],
                    ),
                    if (controller.notificationPlan != null && (controller.notificationPlan!.overdue > 0 || controller.notificationPlan!.critical > 0)) ...[
                      const SizedBox(height: 16),
                      _AlertBanner(
                        overdue: controller.notificationPlan!.overdue,
                        critical: controller.notificationPlan!.critical,
                        text: controller.notificationPlan!.urgentSummary ?? 'Есть документы, требующие внимания',
                        onView: () => context.go('/registry?filter=overdue'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({required this.overdue, required this.critical, required this.warning, required this.inbox, required this.total, required this.onInbox});

  final int overdue;
  final int critical;
  final int warning;
  final int inbox;
  final int total;
  final VoidCallback onInbox;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final base = dark ? const Color(0xFF0D3B41) : DocRadarColors.petrol;
    final problem = overdue + critical;
    final headline = total == 0
        ? 'Начните с загрузки первого документа'
        : problem == 0
            ? 'Срочных проблем нет — держите руку на пульсе'
            : '$problem ${pluralRu(problem, 'документ требует', 'документа требуют', 'документов требуют')} немедленного внимания';
    final sub = total == 0
        ? 'Перетащите PDF или сканы во «Входящие»: DocRadar распознает реквизиты офлайн и рассчитает срок по календарю РФ.'
        : 'Под контролем $total ${pluralRu(total, 'документ', 'документа', 'документов')} · просрочено $overdue · критично $critical · внимание $warning${inbox > 0 ? ' · во входящих $inbox' : ''}';
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [base, Color.lerp(base, Colors.black, 0.35)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(22),
      ),
      child: LayoutBuilder(builder: (context, c) {
        final narrow = c.maxWidth < 640;
        final text = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999)),
                child: Row(mainAxisSize: MainAxisSize.min, children: const [
                  Icon(Icons.wifi_off_rounded, size: 14, color: Colors.white),
                  SizedBox(width: 6),
                  Text('100% локально · без облака', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              ),
            ]),
            const SizedBox(height: 12),
            Text(headline, style: theme.textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800, height: 1.15)),
            const SizedBox(height: 8),
            Text(sub, style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white.withValues(alpha: 0.82), height: 1.45)),
            if (narrow) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: base),
                onPressed: onInbox,
                icon: const Icon(Icons.inbox_rounded, size: 18),
                label: const Text('Открыть входящие'),
              ),
            ],
          ],
        );
        final radar = Container(
          width: 86,
          height: 86,
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: 0.25))),
          child: const Icon(Icons.radar_rounded, size: 46, color: Colors.white),
        );
        if (narrow) return text;
        return Row(children: [Expanded(child: text), const SizedBox(width: 16), radar]);
      }),
    );
  }
}

class _StatusDonut extends StatelessWidget {
  const _StatusDonut({required this.counts, required this.total});
  final Map<TrafficStatus, int> counts;
  final int total;

  static const _order = [
    TrafficStatus.overdue,
    TrafficStatus.critical,
    TrafficStatus.warning,
    TrafficStatus.inProgress,
    TrafficStatus.ok,
    TrafficStatus.done,
    TrafficStatus.archived,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final present = _order.where((s) => (counts[s] ?? 0) > 0).toList();
    final sum = present.fold<int>(0, (a, s) => a + (counts[s] ?? 0));
    return LayoutBuilder(builder: (context, c) {
      final narrow = c.maxWidth < 380;
      final chart = SizedBox(
        width: 172,
        height: 172,
        child: Stack(
          alignment: Alignment.center,
          children: [
            PieChart(PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: 54,
              startDegreeOffset: -90,
              sections: [
                for (final s in present)
                  PieChartSectionData(
                    value: (counts[s] ?? 0).toDouble(),
                    color: s.color,
                    radius: 26,
                    showTitle: false,
                    cornerRadius: 4,
                  ),
              ],
            )),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$sum', style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.0)),
              Text('документов', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ]),
          ],
        ),
      );
      final legend = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final s in present)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: s.color, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(child: Text(s.labelRu, style: theme.textTheme.bodySmall)),
                Text('${counts[s]}', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                SizedBox(
                  width: 42,
                  child: Text('${sum == 0 ? 0 : ((counts[s] ?? 0) * 100 / sum).round()}%', textAlign: TextAlign.right, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ),
              ]),
            ),
        ],
      );
      if (narrow) return Column(children: [chart, const SizedBox(height: 12), legend]);
      return Row(children: [chart, const SizedBox(width: 18), Expanded(child: legend)]);
    });
  }
}

class _DeadlineRow extends StatelessWidget {
  const _DeadlineRow({required this.view, required this.onTap});
  final DocumentView view;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = view;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            SoftIcon(icon: docTypeIconData(v.doc.docType), color: v.status.color, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text('${v.docTypeRu}${(v.doc.docNumber ?? '').isNotEmpty ? ' · № ${v.doc.docNumber}' : ''}${(v.doc.ownerName ?? '').trim().isNotEmpty ? ' · ${v.doc.ownerName}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                StatusPill(status: v.status, compact: true),
                const SizedBox(height: 4),
                Text(deadlineSummary(v), style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.onTap, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = danger ? theme.colorScheme.error : theme.colorScheme.primary;
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), foregroundColor: theme.colorScheme.onSurface),
      icon: Icon(icon, size: 18, color: color),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.icon, required this.label, required this.value, required this.color});
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 200),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLowest, borderRadius: BorderRadius.circular(14), border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(width: 10),
        Text(value, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

class _AlertBanner extends StatelessWidget {
  const _AlertBanner({required this.overdue, required this.critical, required this.text, required this.onView});
  final int overdue;
  final int critical;
  final String text;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = overdue > 0 ? DocRadarColors.trafficOverdue : DocRadarColors.trafficCritical;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16), border: Border.all(color: color.withValues(alpha: 0.35))),
      child: Row(children: [
        Icon(Icons.notifications_active_rounded, color: color),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.35))),
        const SizedBox(width: 8),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: color), onPressed: onView, child: const Text('Показать')),
      ]),
    );
  }
}
