import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import '../archive/presentation/on_demand_pdf_viewer.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/step_up_auth.dart';

/// Kiosk / Inspection mode (E4.1): only the selected documents remain visible.
/// The sidebar, global search, settings and all other folders are hidden;
/// leaving the mode requires biometrics or the master password.
class InspectionModeScreen extends StatelessWidget {
  const InspectionModeScreen({super.key});

  Future<void> _exit(BuildContext context) async {
    final verified = await requestStepUp(
      context,
      reason: 'Подтвердите личность, чтобы выйти из режима показа',
      title: 'Выход из режима показа',
      message: 'В режиме показа скрыты меню, поиск, настройки и остальные папки. Для выхода подтвердите биометрией или мастер-паролем.',
    );
    if (!verified || !context.mounted) return;
    AppScope.read(context).exitInspectionMode();
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final docs = controller.inspectionViews;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exit(context);
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Row(
            children: [
              const Icon(Icons.visibility_rounded, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Режим показа: ${controller.inspectionTitle}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.tonalIcon(
                onPressed: () => _exit(context),
                icon: const Icon(Icons.lock_rounded, size: 17),
                label: const Text('Выйти из режима'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: docs.isEmpty
              ? const EmptyState(
                  icon: Icons.visibility_off_outlined,
                  title: 'Нет документов для показа',
                  message: 'Выберите папку или пакет с документами и войдите в режим показа снова.',
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = constraints.maxWidth >= 1100
                        ? 3
                        : constraints.maxWidth >= 680
                        ? 2
                        : 1;
                    return GridView.builder(
                      padding: const EdgeInsets.all(18),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: cols == 1 ? 2.4 : 1.55,
                      ),
                      itemCount: docs.length,
                      itemBuilder: (context, i) => _InspectionDocCard(
                        view: docs[i],
                        onOpen: () => _openDoc(context, docs[i]),
                      ),
                    );
                  },
                ),
        ),
        floatingActionButton: docs.isEmpty
            ? null
            : FloatingActionButton.extended(
                onPressed: () => _exit(context),
                icon: const Icon(Icons.lock_rounded),
                label: const Text('Выйти из режима'),
              ),
      ),
    );
  }

  void _openDoc(BuildContext context, DocumentView view) {
    showDialog<void>(
      context: context,
      builder: (_) => _InspectionDocDialog(view: view),
    );
  }
}

class _InspectionDocCard extends StatelessWidget {
  const _InspectionDocCard({required this.view, required this.onOpen});
  final DocumentView view;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = view.status;
    final color = status.color;
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      status.shortLabelRu,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: trafficForegroundColor(color, theme.brightness),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(view.docTypeRu, style: theme.textTheme.labelSmall),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Text(
                  view.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if ((view.doc.docNumber ?? '').isNotEmpty)
                Text(
                  '№ ${view.doc.docNumber}',
                  style: theme.textTheme.bodySmall,
                ),
              const SizedBox(height: 4),
              Text(
                [
                  if ((view.doc.issuer ?? '').isNotEmpty) view.doc.issuer!,
                  if (view.effectiveDueDate != null)
                    'срок ${formatDate(view.effectiveDueDate!)}',
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InspectionDocDialog extends StatefulWidget {
  const _InspectionDocDialog({required this.view});
  final DocumentView view;

  @override
  State<_InspectionDocDialog> createState() => _InspectionDocDialogState();
}

class _InspectionDocDialogState extends State<_InspectionDocDialog> {
  final Map<String, String> _ocr = {};
  bool _loading = true;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _loadOcr();
  }

  Future<void> _loadOcr() async {
    final controller = AppScope.read(context);
    final atts = widget.view.attachments
        .where((a) => a.isDeleted == 0)
        .toList();
    final result = <String, String>{};
    for (final a in atts) {
      result[a.id] = (await controller.ocrTextForAttachment(a)).trim();
    }
    if (!mounted) return;
    setState(() {
      _ocr
        ..clear()
        ..addAll(result);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final theme = Theme.of(context);
    final attachments = view.attachments
        .where((a) => a.isDeleted == 0)
        .toList();
    final items = view.actionItems.where((a) => a.isDeleted == 0).toList();
    return AlertDialog(
      title: Text(view.title),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [
                  view.docTypeRu,
                  if ((view.doc.docNumber ?? '').isNotEmpty)
                    '№ ${view.doc.docNumber}',
                  if ((view.doc.issuer ?? '').isNotEmpty) view.doc.issuer!,
                ].join(' · '),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                [
                  if (view.issueDate != null)
                    'выдан ${formatDate(view.issueDate!)}',
                  if (view.effectiveDueDate != null)
                    'срок до ${formatDate(view.effectiveDueDate!)}',
                ].join(' · '),
                style: theme.textTheme.bodySmall,
              ),
              if ((view.doc.notes ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(view.doc.notes!, style: theme.textTheme.bodyMedium),
              ],
              if (attachments.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Файлы и распознанный текст (${attachments.length})',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(),
                  ),
                for (final a in attachments)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    leading: Icon(
                      a.role == 'signature'
                          ? Icons.verified_user_outlined
                          : Icons.description_outlined,
                      size: 18,
                    ),
                    title: Text(a.originalFilename),
                    subtitle: Text(
                      '${a.role == 'signature' ? 'ЭЦП' : a.mimeType} · ${formatBytes(a.sizeBytes)}',
                    ),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    OnDemandPdfViewerScreen(attachmentId: a.id),
                              ),
                            );
                          },
                          icon: const Icon(Icons.visibility_outlined, size: 16),
                          label: const Text('Открыть файл'),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SelectableText(
                          (_ocr[a.id] ?? '').isEmpty
                              ? 'Текст OCR для этого файла ещё не распознан.'
                              : _ocr[a.id]!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
              if (items.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Пункты (${items.length})',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                for (final a in items)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      a.status == 'done'
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked,
                      size: 18,
                    ),
                    title: Text(a.description),
                    subtitle: Text('срок ${formatDate(msToDate(a.dueDate))}'),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
      ],
    );
  }
}
