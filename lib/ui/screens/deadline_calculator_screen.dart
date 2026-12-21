import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../core/calendar/deadline_calculator.dart';
import '../../core/utils/clipboard_guard.dart';
import '../../core/utils/dr_date.dart';
import '../widgets/common.dart';
import '../widgets/new_document_dialog.dart';

/// Offline deadline calculator: start date + N calendar/workdays with the
/// Russian production calendar, backwards mode for lead-time windows and a
/// weekend warning when a fixed calendar deadline falls on a day off.
class DeadlineCalculatorScreen extends StatefulWidget {
  const DeadlineCalculatorScreen({super.key});

  @override
  State<DeadlineCalculatorScreen> createState() => _DeadlineCalculatorScreenState();
}

class _DeadlineCalculatorScreenState extends State<DeadlineCalculatorScreen> {
  final _startCtrl = TextEditingController();
  final _countCtrl = TextEditingController(text: '10');
  DateTime _start = dateOnly(DateTime.now());
  String _mode = 'calendar';
  bool _backwards = false;

  @override
  void initState() {
    super.initState();
    _startCtrl.text = formatDate(_start);
  }

  @override
  void dispose() {
    _startCtrl.dispose();
    _countCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickStart() async {
    final picked = await pickDateRu(
      context,
      initial: _start,
      helpText: 'Дата отсчёта срока',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _start = dateOnly(picked);
      _startCtrl.text = formatDate(_start);
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final count = int.tryParse(_countCtrl.text.trim());
    final result = count == null || count < 0
        ? null
        : DeadlineCalculator.calculate(
            start: _start,
            count: count,
            mode: _mode,
            backwards: _backwards,
            calendar: controller.calendar,
            today: DateTime.now(),
          );
    final unit = _mode == 'workdays' ? 'рабочих' : 'календарных';

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final pad = wide ? 28.0 : 16.0;
      return ListView(
        padding: EdgeInsets.fromLTRB(pad, pad, pad, 36),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PageHeader(
                    title: 'Калькулятор сроков',
                    subtitle: 'Отсчитайте срок в календарных или рабочих днях по производственному календарю РФ (2025–2028) — с предупреждением о выходных',
                  ),
                  const SizedBox(height: 14),
                  SectionCard(
                    title: 'Параметры расчёта',
                    icon: Icons.calculate_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _startCtrl,
                                readOnly: true,
                                onTap: _pickStart,
                                decoration: const InputDecoration(
                                  labelText: 'Дата отсчёта',
                                  prefixIcon: Icon(Icons.event_rounded, size: 19),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            IconButton.filledTonal(
                              tooltip: 'Выбрать дату',
                              onPressed: _pickStart,
                              icon: const Icon(Icons.calendar_month_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        LayoutBuilder(builder: (context, c) {
                          final narrow = c.maxWidth < 560;
                          final daysField = TextField(
                            controller: _countCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: 'Количество $unit дней',
                              prefixIcon: const Icon(Icons.timer_outlined, size: 19),
                            ),
                          );
                          final modeSwitch = SegmentedButton<String>(
                            showSelectedIcon: false,
                            segments: const [
                              ButtonSegment(value: 'calendar', label: Text('Календарные')),
                              ButtonSegment(value: 'workdays', label: Text('Рабочие')),
                            ],
                            selected: {_mode},
                            onSelectionChanged: (v) => setState(() => _mode = v.first),
                          );
                          if (narrow) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                daysField,
                                const SizedBox(height: 10),
                                Align(alignment: Alignment.centerLeft, child: modeSwitch),
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: daysField),
                              const SizedBox(width: 10),
                              Expanded(child: modeSwitch),
                            ],
                          );
                        }),
                        const SizedBox(height: 6),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _backwards,
                          onChanged: (v) => setState(() => _backwards = v),
                          title: const Text('Отсчитать назад от даты'),
                          subtitle: const Text('Например, «подать не позднее»: N дней до наступления срока'),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Правовые сроки считаются по рабочим дням (ст. 14 ТК РФ); календарные дни полезны для сроков ответа на письма и договоров. Праздники и перенесённые выходные учтены в календаре РФ.',
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (result == null)
                    SectionCard(
                      title: 'Результат',
                      icon: Icons.event_busy_outlined,
                      child: Text('Введите целое неотрицательное число дней.', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    )
                  else
                    SectionCard(
                      title: 'Результат',
                      icon: Icons.event_available_rounded,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(formatDateLongRu(result.deadline), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 6),
                          Text(
                            result.daysLeft < 0
                                ? 'Срок уже прошёл: ${-result.daysLeft} ${pluralRu(-result.daysLeft, 'день', 'дня', 'дней')} назад (относительно сегодня).'
                                : result.daysLeft == 0
                                    ? 'Срок наступает сегодня.'
                                    : 'До срока осталось ${result.daysLeft} ${pluralRu(result.daysLeft, 'день', 'дня', 'дней')} (${_mode == 'workdays' ? 'рабочих' : 'календарных'}).',
                            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          ),
                          if (result.weekendWarning != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.tertiaryContainer.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.weekend_outlined, size: 20, color: theme.colorScheme.onTertiaryContainer),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      result.weekendWarning!,
                                      style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600, color: theme.colorScheme.onTertiaryContainer),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () async {
                                  await ClipboardGuard.copy(formatDate(result.deadline));
                                  if (context.mounted) showSnack(context, 'Дата скопирована в буфер обмена.');
                                },
                                icon: const Icon(Icons.copy_rounded, size: 17),
                                label: const Text('Копировать дату'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  await ClipboardGuard.copy('Срок: ${formatDate(result.deadline)} (${formatIsoDate(result.deadline)})');
                                  if (context.mounted) showSnack(context, 'Строка со сроком скопирована.');
                                },
                                icon: const Icon(Icons.notes_rounded, size: 17),
                                label: const Text('Копировать строку'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  SectionCard(
                    title: 'Подсказка',
                    icon: Icons.lightbulb_outline_rounded,
                    child: Text(
                      'Хотите зафиксировать срок в карточке? Создайте документ, укажите дату отсчёта и включите «Рабочие дни» — DocRadar сам рассчитает дату окончания, окно подачи и напоминания.',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.45),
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
