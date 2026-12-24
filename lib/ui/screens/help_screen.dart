import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../core/app_version.dart';
import '../../core/utils/app_help.dart';
import '../widgets/common.dart';

/// Built-in Help screen: hotkeys, OCR engine diagnostics, offline/security
/// guarantees and quick links to the new tools.
class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key});

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  String _ocrEngine = 'Проверка движка OCR…';
  bool _runningOcr = false;
  String? _ocrMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadEngine());
  }

  Future<void> _loadEngine() async {
    if (!mounted) return;
    final controller = AppScope.read(context);
    final desc = await controller.ocrEngineDescription();
    if (mounted) setState(() => _ocrEngine = desc);
  }

  Future<void> _runPendingOcr() async {
    if (_runningOcr) return;
    final controller = AppScope.read(context);
    setState(() {
      _runningOcr = true;
      _ocrMessage = null;
    });
    try {
      final summary = await controller.runPendingOcrQueue();
      if (!mounted) return;
      setState(() {
        _runningOcr = false;
        _ocrMessage = summary.messageRu;
      });
      await _loadEngine();
    } catch (_) {
      if (mounted) {
        setState(() {
          _runningOcr = false;
          _ocrMessage = 'Не удалось выполнить распознавание.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final pending = controller.pendingOcrAttachments.length;
    final zoom = MediaQuery.textScalerOf(context).scale(1).clamp(0.8, 1.6);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final pad = wide ? 28.0 : 16.0;
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const PageHeader(
                      title: 'Справка и возможности',
                      subtitle: 'Горячие клавиши, диагностика OCR, офлайн-безопасность и быстрые переходы к инструментам DocRadar',
                    ),
                    const SizedBox(height: 14),
                    SectionCard(
                      title: 'Распознавание текста (OCR)',
                      subtitle: 'Движок на этом устройстве и очередь ожидающих сканов',
                      icon: Icons.document_scanner_outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                controller.ocrEngineAvailable
                                    ? Icons.check_circle_rounded
                                    : Icons.error_outline_rounded,
                                size: 20,
                                color: controller.ocrEngineAvailable
                                    ? Colors.green.shade700
                                    : theme.colorScheme.error,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SelectableText(
                                  _ocrEngine,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          for (final step in AppHelp.ocrSteps) ...[
                            _InfoLine(entry: step),
                            const SizedBox(height: 6),
                          ],
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed:
                                    _runningOcr ||
                                        controller.busy ||
                                        pending == 0
                                    ? null
                                    : _runPendingOcr,
                                icon: _runningOcr
                                    ? const SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.playlist_play_rounded,
                                        size: 18,
                                      ),
                                label: Text(
                                  pending == 0
                                      ? 'Нет ожидающих OCR'
                                      : 'Распознать ожидающие ($pending)',
                                ),
                              ),
                              if (controller.busy)
                                OutlinedButton.icon(
                                  onPressed: controller.busy
                                      ? controller.requestCancel
                                      : null,
                                  icon: const Icon(
                                    Icons.stop_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('Отменить'),
                                ),
                            ],
                          ),
                          if (_ocrMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _ocrMessage!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SectionCard(
                      title: 'Горячие клавиши и ускорители',
                      icon: Icons.keyboard_alt_outlined,
                      child: Column(
                        children: [
                          for (final e in AppHelp.shortcuts)
                            _InfoLine(entry: e, monoKey: true),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SectionCard(
                      title: 'Быстрые переходы',
                      icon: Icons.explore_outlined,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ActionChip(
                            avatar: const Icon(
                              Icons.calculate_outlined,
                              size: 17,
                            ),
                            label: const Text('Калькулятор сроков'),
                            onPressed: () => context.go('/calculator'),
                          ),
                          ActionChip(
                            avatar: const Icon(
                              Icons.document_scanner_outlined,
                              size: 17,
                            ),
                            label: const Text('Сканер документов'),
                            onPressed: () => context.go('/scan'),
                          ),
                          ActionChip(
                            avatar: const Icon(
                              Icons.file_copy_outlined,
                              size: 17,
                            ),
                            label: const Text('Дубликаты'),
                            onPressed: () => context.go('/duplicates'),
                          ),
                          ActionChip(
                            avatar: const Icon(
                              Icons.bookmarks_outlined,
                              size: 17,
                            ),
                            label: const Text('Шаблоны карточек'),
                            onPressed: () => context.go('/templates'),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.history_rounded, size: 17),
                            label: const Text('Журнал действий'),
                            onPressed: () => context.go('/audit'),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.grid_on_rounded, size: 17),
                            label: const Text('Матрица контроля'),
                            onPressed: () => context.go('/matrix'),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.sync_rounded, size: 17),
                            label: const Text('Синхронизация'),
                            onPressed: () => context.go('/sync'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SectionCard(
                      title: 'Офлайн и безопасность',
                      icon: Icons.shield_outlined,
                      child: Column(
                        children: [
                          for (final e in AppHelp.securityFacts)
                            _InfoLine(entry: e),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SectionCard(
                      title: 'Сводка состояния',
                      icon: Icons.monitor_heart_outlined,
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _StatChip(
                            label: 'Документов в реестре',
                            value: '${controller.visibleViews.length}',
                          ),
                          _StatChip(
                            label: 'Во входящих',
                            value: '${controller.inboxViews.length}',
                          ),
                          _StatChip(
                            label: 'В корзине',
                            value: '${controller.trashedViews.length}',
                          ),
                          _StatChip(label: 'Ожидают OCR', value: '$pending'),
                          _StatChip(
                            label: 'Напоминаний запланировано',
                            value: '${controller.notificationsScheduled}',
                          ),
                          _StatChip(
                            label: 'Схема БД',
                            value: 'v5 · SQLCipher + FTS5',
                          ),
                          _StatChip(
                            label: 'Масштаб текста',
                            value: '${(zoom * 100).round()}%',
                          ),
                          _StatChip(
                            label: 'Версия DocRadar',
                            value: '$appVersionName (сборка $appVersionCode)',
                          ),
                          _StatChip(
                            label: 'Автообновление',
                            value: controller.settings.autoUpdateEnabled
                                ? controller.settings.autoUpdateOnlineEnabled
                                      ? 'включено (папка + зеркало + GitHub)'
                                      : 'включено (папка/зеркало без фоновой сети)'
                                : 'выключено',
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
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.entry, this.monoKey = false});
  final HelpEntry entry;
  final bool monoKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (monoKey) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              constraints: const BoxConstraints(minWidth: 128),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Text(
                entry.key,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                entry.description,
                style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
              ),
            ),
          ],
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 170,
          child: Text(
            entry.key,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: Text(
            entry.description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.55,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
