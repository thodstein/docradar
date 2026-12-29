import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' as d;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/ai/ai_privacy_gate.dart';
import '../../core/archive/asn_service.dart';
import '../../core/calendar/recurrence_rule.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/database/app_database.dart';
import '../../core/documents/ocr_diff.dart';
import '../../core/pdf/bundle_models.dart';
import '../../core/utils/clipboard_guard.dart';
import '../../core/utils/dr_date.dart';
import '../../data/document_repository.dart';
import '../../data/models.dart';
import '../../features/archive/presentation/widgets/folder_tree_widget.dart';
import '../../features/archive/presentation/widgets/physical_location_card.dart';
import '../../features/archive/presentation/widgets/routing_suggestion_bar.dart';
import '../widgets/common.dart';
import '../widgets/ai_vault_qa_dialog.dart';
import '../widgets/cover_letter_dialog.dart';
import '../widgets/document_card_editor.dart';
import '../widgets/document_files.dart';
import '../widgets/new_document_dialog.dart';
import '../widgets/pickers.dart';
import '../widgets/tag_chip.dart';

const linkTypeLabels = <String, String>{
  'related': 'Связанный документ',
  'basis': 'Основание',
  'response': 'Ответ / реакция',
  'addendum': 'Дополнение',
  'version': 'Предыдущая версия',
  'substitute': 'Замена',
};

class DocumentScreen extends StatefulWidget {
  const DocumentScreen({
    super.key,
    required this.docId,
    this.initialAttachmentId,
    this.initialTab,
  });

  final String docId;
  final String? initialAttachmentId;
  final String? initialTab;

  @override
  State<DocumentScreen> createState() => _DocumentScreenState();
}

class _DocumentScreenState extends State<DocumentScreen> {
  int _tab = 0;
  Map<String, Map<int, List<NormalizedRect>>> _redactions = {};
  List<AuditEntry> _audit = const [];
  AiPrivacyTier _privacyTier = AiPrivacyTier.airgappedLocalOnly;
  AiDocumentInsightRow? _insight;
  String? _loadedRedactionsFor;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tab = switch (widget.initialTab) {
      'files' => 1,
      'items' => 2,
      'links' || 'history' => 3,
      _ => 0,
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final view = AppScope.of(context).viewById(widget.docId);
    if (view != null && _loadedRedactionsFor != view.id) {
      _loadedRedactionsFor = view.id;
      _redactions = _parseRedactions(view.doc.customFieldsJson);
      _reloadAudit();
      _reloadAiMeta(view);
    }
  }

  Future<void> _reloadAiMeta(DocumentView view) async {
    final c = AppScope.read(context);
    final tier = await c.resolveDocumentPrivacyTier(view);
    final ins = await c.loadDocumentInsight(view.id);
    if (!mounted || _loadedRedactionsFor != view.id) return;
    setState(() {
      _privacyTier = tier;
      _insight = ins;
    });
  }

  Future<void> _showSmartInspectorDialog(AiDocumentInsightRow insight) async {
    List<dynamic> deadlines = const [];
    List<dynamic> risks = const [];
    try {
      deadlines = jsonDecode(insight.extractedDeadlinesJson) as List;
    } catch (_) {}
    try {
      risks = jsonDecode(insight.extractedRisksJson) as List;
    } catch (_) {}
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Результат «Умного инспектора»'),
        content: SizedBox(
          width: 580,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(insight.summaryRu),
                if (deadlines.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Выявленные сроки:',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final item in deadlines)
                    if (item is Map)
                      Text(
                        '• ${item['label'] ?? ''} (${item['kind'] ?? 'control'})'
                        '${item['date_iso'] != null && item['date_iso'].toString() != 'null' ? ' — до ${item['date_iso']}' : ''}',
                      ),
                ],
                if (risks.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Риски и нарушения:',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final item in risks)
                    if (item is Map)
                      Text(
                        '• [${item['severity'] ?? 'medium'}] ${item['clause'] ?? ''}: ${item['description'] ?? ''}',
                      ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPrivacyTierDialog(DocumentView view) async {
    final c = AppScope.read(context);
    var current = await c.resolveDocumentPrivacyTier(view);
    if (!mounted) return;
    final termsCtrl = TextEditingController();
    final chosen = await showDialog<AiPrivacyTier>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Политика приватности для ИИ'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final t in AiPrivacyTier.values)
                  RadioListTile<AiPrivacyTier>(
                    value: t,
                    groupValue: current,
                    title: Text(t.labelRu),
                    subtitle: Text(t.dbValue),
                    onChanged: (v) {
                      if (v != null) setLocal(() => current = v);
                    },
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: termsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Доп. стоп-слова через запятую (необязательно)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, current),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    final terms = termsCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    termsCtrl.dispose();
    if (chosen == null || !mounted) return;
    await c.setPrivacyRule(
      scopeType: 'DOCUMENT',
      scopeId: view.id,
      tier: chosen,
      customRedactionTerms: terms,
    );
    if (mounted) {
      setState(() => _privacyTier = chosen);
      showSnack(context, 'Политика ИИ обновлена: ${chosen.labelRu}');
    }
  }

  static Map<String, Map<int, List<NormalizedRect>>> _parseRedactions(
    String customFieldsJson,
  ) {
    final out = <String, Map<int, List<NormalizedRect>>>{};
    try {
      final root = jsonDecode(customFieldsJson);
      if (root is! Map) return out;
      final raw = root['redactions'];
      if (raw is! Map) return out;
      raw.forEach((attKey, pages) {
        if (pages is! Map) return;
        final map = <int, List<NormalizedRect>>{};
        pages.forEach((pageKey, list) {
          final page = int.tryParse(pageKey.toString());
          if (page == null || list is! List) return;
          final rects = <NormalizedRect>[];
          for (final item in list) {
            if (item is Map) {
              try {
                rects.add(
                  NormalizedRect.fromJson(item.cast<String, dynamic>()).clamp(),
                );
              } catch (_) {}
            }
          }
          if (rects.isNotEmpty) map[page] = rects;
        });
        if (map.isNotEmpty) out[attKey.toString()] = map;
      });
    } catch (_) {}
    return out;
  }

  Future<void> _reloadAudit() async {
    try {
      final list = await AppScope.read(context).repo.auditFor(widget.docId);
      if (mounted) setState(() => _audit = list);
    } catch (_) {}
  }

  Future<void> _persistRedactions() async {
    final controller = AppScope.read(context);
    try {
      final latest = await controller.repo.loadView(widget.docId);
      if (latest == null) return;
      Map<String, dynamic> cf = {};
      try {
        final decoded = jsonDecode(latest.doc.customFieldsJson);
        if (decoded is Map) cf = decoded.cast<String, dynamic>();
      } catch (_) {}
      final encoded = <String, dynamic>{};
      _redactions.forEach((attId, pages) {
        if (pages.isEmpty) return;
        final pageMap = <String, dynamic>{};
        pages.forEach((page, rects) {
          if (rects.isNotEmpty)
            pageMap['$page'] = rects.map((r) => r.toJson()).toList();
        });
        if (pageMap.isNotEmpty) encoded[attId] = pageMap;
      });
      if (encoded.isEmpty) {
        cf.remove('redactions');
      } else {
        cf['redactions'] = encoded;
      }
      await controller.repo.patchDocument(
        widget.docId,
        DocumentsCompanion(customFieldsJson: d.Value(jsonEncode(cf))),
        auditEvent: 'redactions_changed',
        auditPayload: {'attachments': encoded.length},
      );
      await controller.refresh();
      unawaitedAudit();
    } catch (_) {}
  }

  void unawaitedAudit() {
    // ignore: discarded_futures
    _reloadAudit();
  }

  void _onRedactionsChanged(
    String attId,
    Map<int, List<NormalizedRect>> zones,
  ) {
    final next = {..._redactions};
    if (zones.isEmpty) {
      next.remove(attId);
    } else {
      next[attId] = zones;
    }
    setState(() => _redactions = next);
    // ignore: discarded_futures
    _persistRedactions();
  }

  Future<void> _run(
    Future<void> Function() action, {
    String? okMessage,
    Future<void> Function()? undoAction,
    String undoLabel = 'Отменить',
  }) async {
    if (_busy) return;
    final controller = AppScope.read(context);
    setState(() => _busy = true);
    try {
      await action();
      await controller.refresh();
      if (mounted && okMessage != null) {
        if (undoAction != null) {
          showUndoSnack(context, okMessage, () async {
            try {
              await undoAction();
              await controller.refresh();
            } catch (_) {}
          }, actionLabel: undoLabel);
        } else {
          showSnack(context, okMessage);
        }
      }
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось выполнить действие: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _snooze(DocumentView view) async {
    final picked = await pickDateRu(
      context,
      initial:
          view.effectiveDueDate ??
          dateOnly(DateTime.now()).add(const Duration(days: 7)),
      helpText: 'Новый срок исполнения',
    );
    if (picked == null || !mounted) return;
    final controller = AppScope.read(context);
    await _run(
      () => controller.repo.snoozeDueDate(view.id, picked),
      okMessage: 'Срок перенесён на ${formatDate(picked)}.',
    );
  }

  Future<void> _snoozeReminder(DocumentView view) async {
    final controller = AppScope.read(context);
    final currentUntil = controller.reminderSnoozeUntil(view.id);
    final result = await showDialog<_ReminderSnoozeResult>(
      context: context,
      builder: (_) => _ReminderSnoozeDialog(currentUntil: currentUntil),
    );
    if (result == null || !mounted) return;
    if (result.clear) {
      await _run(
        () => controller.clearReminderSnooze(view.id),
        okMessage: 'Напоминания возобновлены.',
      );
    } else if (result.until != null) {
      final until = result.until!;
      await _run(
        () => controller.snoozeReminder(view.id, until),
        okMessage: 'Напоминания отложены до ${formatDateTime(until)}.',
      );
    }
  }

  Future<void> _delete(DocumentView view) async {
    final ok = await confirmAction(
      context,
      title: 'Удалить документ?',
      message:
          '«${view.title}» будет перемещён в корзину. Его можно восстановить ${TrashPolicy.periodFor(AppScope.read(context).settings.trashRetentionDays)} — вложения и история сохранятся.',
      confirmLabel: 'В корзину',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final controller = AppScope.read(context);
    await controller.repo.softDeleteDocument(view.id);
    await controller.refresh();
    if (mounted) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: const Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 18),
              SizedBox(width: 8),
              Expanded(child: Text('Документ перемещён в корзину.')),
            ],
          ),
          action: SnackBarAction(
            label: 'Отменить',
            onPressed: () async {
              try {
                await controller.repo.restoreDocument(view.id);
                await controller.refresh();
              } catch (_) {}
            },
          ),
        ),
      );
      context.go('/registry');
    }
  }

  Future<void> _duplicate(DocumentView view) async {
    if (_busy) return;
    final controller = AppScope.read(context);
    setState(() => _busy = true);
    String? createdId;
    try {
      final created = await controller.repo.duplicateDocument(view.id);
      createdId = created.id;
      await controller.refresh();
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось создать копию: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (createdId != null && mounted) {
      showSnack(context, 'Создана копия документа.');
      context.go('/doc/$createdId');
    }
  }

  Future<void> _newVersion(DocumentView view) async {
    final result = await showDialog<({DateTime issue, DateTime due})>(
      context: context,
      builder: (_) => _NewVersionDialog(view: view),
    );
    if (result == null || !mounted) return;
    final controller = AppScope.read(context);
    final DocumentView created;
    try {
      created = await controller.repo.createNewVersion(
        view.id,
        newIssueDate: result.issue,
        newDueDate: result.due,
      );
      await controller.refresh();
    } catch (e) {
      if (mounted)
        showSnack(context, 'Не удалось создать версию: $e', error: true);
      return;
    }
    if (mounted) {
      showSnack(
        context,
        'Новая версия создана. Предыдущая версия перемещена в архив.',
      );
      context.go('/doc/${created.id}');
    }
  }

  // ---------------------------------------------------------------------------
  // Quick copy: details line and reminder template
  // ---------------------------------------------------------------------------

  String _docRef(DocumentView view) {
    final num = (view.doc.docNumber ?? '').trim();
    final issue = view.issueDate;
    if (num.isNotEmpty && issue != null) return '№$num от ${formatDate(issue)}';
    if (num.isNotEmpty) return '№$num';
    return '«${view.title}»';
  }

  Future<void> _copyDetails(DocumentView view) async {
    final controller = AppScope.read(context);
    final line = controller.requisitesFor(view);
    await ClipboardGuard.copy(line);
    if (mounted) showSnack(context, 'Реквизиты скопированы: $line');
  }

  Future<void> _openCoverLetter(DocumentView view) async {
    await showDialog<void>(
      context: context,
      builder: (_) => CoverLetterDialog(view: view),
    );
  }

  Future<void> _copyReminder(DocumentView view) async {
    final controller = AppScope.read(context);
    final picked = await showDialog<int>(
      context: context,
      builder: (_) => _ReminderTargetDialog(view: view),
    );
    if (picked == null || !mounted) return;
    final today = controller.repo.today;
    final cal = controller.calendar;
    final item = picked < 0
        ? null
        : view.actionItems.where((a) => a.isDeleted == 0).toList()[picked];
    final b = StringBuffer()..writeln('Здравствуйте!');
    b.writeln();
    if (item != null) {
      final num = (item.itemNumber ?? '').trim();
      b.writeln(
        'Напоминаю о необходимости исполнить пункт${num.isEmpty ? '' : ' $num'} предписания ${_docRef(view)}: «${item.description}».',
      );
      final due = msToDate(item.dueDate);
      if (due != null) {
        final wd = cal.workdaysBetween(today, due);
        final left = wd >= 0
            ? 'осталось рабочих дней: $wd'
            : 'срок просрочен ${-wd} раб. дн.';
        b.writeln('Срок исполнения: ${formatDate(due)} ($left).');
      }
      final assignee = (item.assignee ?? view.doc.ownerName ?? '').trim();
      if (assignee.isNotEmpty) b.writeln('Ответственный: $assignee.');
    } else {
      b.writeln('Напоминаю о документе ${_docRef(view)}: «${view.title}».');
      final due = view.effectiveDueDate;
      if (due != null) {
        final wd = cal.workdaysBetween(today, due);
        final left = wd >= 0
            ? 'осталось рабочих дней: $wd'
            : 'срок просрочен ${-wd} раб. дн.';
        b.writeln('Срок исполнения: ${formatDate(due)} ($left).');
      }
      final owner = (view.doc.ownerName ?? '').trim();
      if (owner.isNotEmpty) b.writeln('Ответственный: $owner.');
    }
    b.writeln();
    b.write('Прошу сообщить о статусе исполнения. Спасибо!');
    final text = b.toString();
    await ClipboardGuard.copy(text);
    if (mounted)
      showSnack(
        context,
        'Напоминание скопировано — вставьте его в мессенджер или письмо.',
      );
  }

  // ---------------------------------------------------------------------------
  // Paper original custody
  // ---------------------------------------------------------------------------

  Future<void> _custodyOut(DocumentView view) async {
    final holderCtrl = TextEditingController(
      text: view.doc.custodyHolder ?? view.doc.ownerName ?? '',
    );
    final holder = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Выдать оригинал'),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: holderCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Кому передан оригинал *',
              hintText: 'ФИО, отдел, орган',
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, holderCtrl.text.trim()),
            child: const Text('Далее'),
          ),
        ],
      ),
    );
    holderCtrl.dispose();
    if (holder == null || holder.trim().isEmpty || !mounted) return;
    final controller = AppScope.read(context);
    final today = controller.repo.today;
    final returnDue = await pickDateRu(
      context,
      initial: today.add(const Duration(days: 7)),
      helpText: 'Контрольный срок возврата оригинала',
    );
    if (returnDue == null || !mounted) return;
    await _run(
      () async {
        final latest = await controller.repo.loadView(view.id) ?? view;
        await controller.repo.updateDocument(
          view.id,
          controller.repo
              .draftFromView(latest)
              .copyWith(
                custodyStatus: 'handed_out',
                custodyHolder: holder.trim(),
                custodyGivenAt: today,
                custodyReturnDue: returnDue,
              ),
        );
      },
      okMessage:
          'Оригинал выдан: ${holder.trim()} · возврат до ${formatDate(returnDue)}.',
    );
  }

  Future<void> _custodyBack(DocumentView view) async {
    final controller = AppScope.read(context);
    await _run(() async {
      final latest = await controller.repo.loadView(view.id) ?? view;
      await controller.repo.updateDocument(
        view.id,
        controller.repo.draftFromView(latest).copyWith(clearCustody: true),
      );
    }, okMessage: 'Оригинал возвращён на место.');
  }

  // ---------------------------------------------------------------------------
  // Correspondence: close with response
  // ---------------------------------------------------------------------------

  Future<void> _promptArchiveAfterCompletion(DocumentView view) async {
    if (!mounted || view.isArchived) return;
    final controller = AppScope.read(context);
    final shouldArchive = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Отправить в Архив?'),
        content: const Text(
          'Документ отмечен как исполненный. Вы можете сразу убрать его в папку Архива или оставить на Радаре.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Оставить на Радаре'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.inventory_2_outlined, size: 17),
            label: const Text('Выбрать папку Архива'),
          ),
        ],
      ),
    );
    if (shouldArchive != true || !mounted) return;
    final picked = await showArchiveFolderPicker(
      context,
      controller.archiveFolders,
      selectedId: view.doc.folderId,
      workspaceId: view.doc.workspaceId,
      title: 'Отправить в Архив',
    );
    if (picked == null || !mounted) return;
    await controller.archiveDocumentToFolder(
      view.id,
      folderId: picked == '__root__' ? null : picked,
    );
    if (mounted) showSnack(context, 'Документ перенесён в Архив.');
  }

  Future<void> _closeCorrespondence(DocumentView view) async {
    final result = await showDialog<_CloseCorrespondenceInput>(
      context: context,
      builder: (_) => _CloseCorrespondenceDialog(view: view),
    );
    if (result == null || !mounted) return;
    final controller = AppScope.read(context);
    await _run(() async {
      File? responseFile;
      File? receiptFile;
      try {
        if (result.responseBytes != null && result.responseName != null) {
          responseFile = await writeScratchFile(
            result.responseName!,
            result.responseBytes!,
          );
        }
        if (result.receiptBytes != null && result.receiptName != null) {
          receiptFile = await writeScratchFile(
            result.receiptName!,
            result.receiptBytes!,
          );
        }
        await controller.repo.closeCorrespondence(
          view.id,
          outgoingNumber: result.outgoingNumber,
          sentDate: result.sentDate,
          method: result.method,
          trackNumber: result.trackNumber,
          responseFile: responseFile,
          receiptFile: receiptFile,
          comment: result.comment,
        );
      } finally {
        for (final f in [responseFile, receiptFile]) {
          if (f == null) continue;
          try {
            if (f.existsSync()) await f.delete();
          } catch (_) {}
        }
      }
    }, okMessage: 'Письмо закрыто ответом №${result.outgoingNumber}.');
    if (mounted) await _promptArchiveAfterCompletion(view);
  }

  // ---------------------------------------------------------------------------
  // Recurring: done in this period
  // ---------------------------------------------------------------------------

  Future<void> _completeRecurring(DocumentView view) async {
    final result = await showDialog<_RecurringDoneInput>(
      context: context,
      builder: (_) => _RecurringDoneDialog(view: view),
    );
    if (result == null || !mounted) return;
    final controller = AppScope.read(context);
    await _run(() async {
      File? proofFile;
      try {
        if (result.proofBytes != null && result.proofName != null) {
          proofFile = await writeScratchFile(
            result.proofName!,
            result.proofBytes!,
          );
        }
        final updated = await controller.repo.completeRecurring(
          view.id,
          completedOn: result.completedOn,
          note: result.note.isEmpty ? null : result.note,
          proofFile: proofFile,
        );
        final nextDue = updated.effectiveDueDate;
        if (mounted) {
          showSnack(
            context,
            nextDue == null
                ? 'Периодический регламент закрыт: следующий срок не задан.'
                : 'Период закрыт. Следующий срок: ${formatDate(nextDue)}.',
          );
        }
      } finally {
        if (proofFile != null) {
          try {
            if (proofFile.existsSync()) await proofFile.delete();
          } catch (_) {}
        }
      }
    }, okMessage: null);
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final view = controller.viewById(widget.docId);

    if (view == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: EmptyState(
            icon: Icons.search_off_rounded,
            title: 'Документ не найден',
            message: 'Возможно, он был удалён или ещё не синхронизирован с этого устройства.',
            action: FilledButton.icon(
              onPressed: () => context.go('/registry'),
              icon: const Icon(Icons.inventory_2_outlined, size: 18),
              label: const Text('В реестр'),
            ),
          ),
        ),
      );
    }

    final showItems =
        view.doc.docType == 'prescription' || view.actionItems.isNotEmpty;
    final activeItems = view.actionItems
        .where((a) => a.isDeleted == 0)
        .toList();
    final tabs = [
      'Карточка',
      'Файлы (${view.attachments.length})',
      if (showItems) 'Пункты (${view.doneActionItems}/${activeItems.length})',
      'Связи и история',
    ];
    final tabIndex = _tab.clamp(0, tabs.length - 1);
    final tabKind = tabIndex == 0
        ? 0
        : (tabIndex == 1 ? 1 : (showItems && tabIndex == 2 ? 2 : 3));
    final isPinned = controller.isDocumentPinned(view.id);
    final Widget body = switch (tabKind) {
      0 => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RoutingSuggestionBar(view: view),
          PhysicalLocationCard(view: view),
          const SizedBox(height: 12),
          DocumentCardEditor(
            view: view,
            onSaved: () => setState(() => _tab = 0),
          ),
        ],
      ),
      1 => DocumentFilesTab(
        view: view,
        initialAttachmentId: widget.initialAttachmentId,
        redactions: _redactions,
        onRedactionsChanged: _onRedactionsChanged,
      ),
      2 => _ActionItemsTab(view: view),
      _ => _LinksAndHistoryTab(
        view: view,
        audit: _audit,
        onDuplicate: () => _duplicate(view),
        onNewVersion: () => _newVersion(view),
        onChanged: () {
          setState(() {});
          unawaitedAudit();
        },
      ),
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        final pad = wide ? 28.0 : 16.0;
        final totalsZones = _redactions.values.fold<int>(
          0,
          (s, m) => s + m.values.fold<int>(0, (a, l) => a + l.length),
        );
        return ListView(
          padding: EdgeInsets.fromLTRB(pad, wide ? 22 : 12, pad, 36),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1220),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconButton(
                          tooltip: 'Назад',
                          onPressed: () => context.canPop()
                              ? context.pop()
                              : context.go('/registry'),
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    view.title,
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          height: 1.15,
                                        ),
                                  ),
                                  StatusPill(status: view.status),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  view.docTypeRu,
                                  if ((view.doc.docNumber ?? '').isNotEmpty)
                                    '№ ${view.doc.docNumber}',
                                  view.categoryLabel,
                                  view.workspace.name,
                                  if (view.isInbox) 'входящий',
                                ].join(' · '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (view.tags.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    for (final t in view.tags.take(5))
                                      TagChip(
                                        name: t.name,
                                        colorHex: t.colorHex,
                                        compact: true,
                                        onTap: () => context.go(
                                          Uri(
                                            path: '/registry',
                                            queryParameters: {
                                              'q': 'tag:"${t.name}"',
                                            },
                                          ).toString(),
                                        ),
                                      ),
                                    if (view.tags.length > 5)
                                      Text(
                                        '+${view.tags.length - 5}',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (view.isInbox)
                          FilledButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _run(
                                    () => controller.repo.markInboxProcessed(
                                      view.id,
                                    ),
                                    okMessage: 'Документ перенесён в реестр.',
                                  ),
                            icon: const Icon(Icons.done_all_rounded, size: 18),
                            label: const Text('Перенести в реестр'),
                          ),
                        FilledButton.tonalIcon(
                          onPressed: view.attachments.isEmpty
                              ? null
                              : () => showDialog<void>(
                                  context: context,
                                  barrierDismissible: false,
                                  builder: (_) => BundleExportDialog(
                                    view: view,
                                    redactions: _redactions,
                                  ),
                                ),
                          icon: const Icon(
                            Icons.picture_as_pdf_rounded,
                            size: 18,
                          ),
                          label: Text(
                            totalsZones > 0
                                ? 'PDF-пакет · вычёркиваний: $totalsZones'
                                : 'PDF-пакет',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => QrLabelDialog(view: view),
                          ),
                          icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                          label: const Text('QR-этикетка'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  if (view.isArchived) {
                                    await controller.unarchiveDocument(view.id);
                                  } else {
                                    String? targetFolderId = view.doc.folderId;
                                    final wsFolders = controller.archiveFolders
                                        .where(
                                          (f) =>
                                              f.isDeleted == 0 &&
                                              f.workspaceId ==
                                                  view.doc.workspaceId,
                                        )
                                        .toList();
                                    if (targetFolderId == null &&
                                        wsFolders.isNotEmpty) {
                                      final picked =
                                          await showArchiveFolderPicker(
                                            context,
                                            controller.archiveFolders,
                                            selectedId: view.doc.folderId,
                                            workspaceId: view.doc.workspaceId,
                                            title: 'Отправить в Архив',
                                          );
                                      if (picked == null) return;
                                      targetFolderId = picked == '__root__'
                                          ? null
                                          : picked;
                                    }
                                    await controller.archiveDocumentToFolder(
                                      view.id,
                                      folderId: targetFolderId,
                                    );
                                  }
                                },
                          icon: Icon(
                            view.isArchived
                                ? Icons.unarchive_outlined
                                : Icons.inventory_2_outlined,
                            size: 18,
                          ),
                          label: Text(
                            view.isArchived ? 'Разархивировать' : 'В архив',
                          ),
                        ),
                        if (view.doc.docType == 'correspondence' &&
                            view.status != TrafficStatus.done)
                          FilledButton.tonalIcon(
                            onPressed: _busy
                                ? null
                                : () => _closeCorrespondence(view),
                            icon: const Icon(
                              Icons.mark_email_read_outlined,
                              size: 18,
                            ),
                            label: const Text('Закрыть ответом'),
                          ),
                        if (view.doc.docType == 'recurring' &&
                            (view.doc.recurrenceRule ?? '').trim().isNotEmpty &&
                            view.status.isActive)
                          FilledButton.tonalIcon(
                            onPressed: _busy
                                ? null
                                : () => _completeRecurring(view),
                            icon: const Icon(
                              Icons.event_repeat_rounded,
                              size: 18,
                            ),
                            label: const Text('Выполнено в этом периоде'),
                          ),
                        PopupMenuButton<String>(
                          tooltip: 'Ещё',
                          enabled: !_busy,
                          onSelected: (action) async {
                            switch (action) {
                              case 'clone':
                                await _duplicate(view);
                              case 'version':
                                await _newVersion(view);
                              case 'snooze':
                                await _snooze(view);
                              case 'snooze_reminder':
                                await _snoozeReminder(view);
                              case 'copy_details':
                                await _copyDetails(view);
                              case 'cover_letter':
                                await _openCoverLetter(view);
                              case 'ask_ai':
                                if (mounted) {
                                  final parts = <String>[];
                                  for (final a in view.attachments) {
                                    final t = (await controller.repo.readOcrText(a) ?? '').trim();
                                    if (t.isNotEmpty) parts.add(t);
                                  }
                                  final ocrText = parts.join('\n\n');
                                  if (!mounted) return;
                                  await showAiVaultQaDialog(
                                    context,
                                    heading: 'ИИ по документу',
                                    contexts: [
                                      (
                                        id: view.id,
                                        title: view.doc.title,
                                        snippet: ocrText.isNotEmpty
                                            ? ocrText
                                            : [
                                                view.doc.category ?? '',
                                                view.doc.issuer ?? '',
                                                view.doc.docNumber ?? '',
                                                view.doc.notes ?? '',
                                              ].where((s) => s.isNotEmpty).join(' · '),
                                      ),
                                    ],
                                  );
                                }
                              case 'smart_inspector':
                                if (mounted) {
                                  setState(() => _busy = true);
                                  try {
                                    final insight = await controller
                                        .runSmartInspector(view);
                                    if (!mounted) return;
                                    setState(() => _insight = insight);
                                    await _showSmartInspectorDialog(insight);
                                  } catch (e) {
                                    if (mounted) {
                                      showSnack(context, '$e', error: true);
                                    }
                                  } finally {
                                    if (mounted) setState(() => _busy = false);
                                  }
                                }
                              case 'ai_draft_reply':
                                if (mounted) {
                                  setState(() => _busy = true);
                                  try {
                                    final draft = await controller
                                        .draftAiMotivatedResponse(view);
                                    if (!mounted) return;
                                    await showDialog<void>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text(
                                          'Проект мотивированного ответа (ИИ)',
                                        ),
                                        content: SizedBox(
                                          width: 600,
                                          child: SingleChildScrollView(
                                            child: SelectableText(draft),
                                          ),
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () {
                                              ClipboardGuard.copy(draft);
                                              showSnack(
                                                context,
                                                'Ответ скопирован в буфер.',
                                              );
                                            },
                                            child: const Text('Копировать'),
                                          ),
                                          FilledButton(
                                            onPressed: () => Navigator.pop(ctx),
                                            child: const Text('Закрыть'),
                                          ),
                                        ],
                                      ),
                                    );
                                  } catch (e) {
                                    if (mounted) {
                                      showSnack(context, '$e', error: true);
                                    }
                                  } finally {
                                    if (mounted) setState(() => _busy = false);
                                  }
                                }
                              case 'ai_version_audit':
                                if (mounted) {
                                  setState(() => _busy = true);
                                  try {
                                    final risks = await controller
                                        .auditDocumentVersionRisks(view);
                                    if (!mounted) return;
                                    await showDialog<void>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text(
                                          'Семантический аудит рисков версий (ИИ)',
                                        ),
                                        content: SizedBox(
                                          width: 560,
                                          child: risks.isEmpty
                                              ? const Text(
                                                  'Критических изменений рисков не выявлено.',
                                                )
                                              : SingleChildScrollView(
                                                  child: Column(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      for (final r in risks)
                                                        ListTile(
                                                          contentPadding:
                                                              EdgeInsets.zero,
                                                          leading: Icon(
                                                            Icons
                                                                .warning_amber_rounded,
                                                            color: r.severity ==
                                                                    'high'
                                                                ? DocRadarColors
                                                                    .trafficOverdue
                                                                : DocRadarColors
                                                                    .trafficWarning,
                                                          ),
                                                          title: Text(
                                                            '${r.category} (${r.severity})',
                                                          ),
                                                          subtitle: Text(
                                                            r.description,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                        ),
                                        actions: [
                                          FilledButton(
                                            onPressed: () => Navigator.pop(ctx),
                                            child: const Text('Закрыть'),
                                          ),
                                        ],
                                      ),
                                    );
                                  } catch (e) {
                                    if (mounted) {
                                      showSnack(context, '$e', error: true);
                                    }
                                  } finally {
                                    if (mounted) setState(() => _busy = false);
                                  }
                                }
                              case 'assign_asn':
                                if (mounted) {
                                  final asn = await controller.assignDocumentAsn(
                                    view.id,
                                  );
                                  if (mounted) {
                                    showSnack(
                                      context,
                                      'Присвоен номер ${AsnService.formatAsn(asn)}.',
                                    );
                                  }
                                }
                              case 'privacy_tier':
                                if (mounted) {
                                  await _showPrivacyTierDialog(view);
                                }
                              case 'pin':
                                try {
                                  final pinned = await controller
                                      .togglePinnedDocument(view.id);
                                  if (!mounted) return;
                                  showSnack(
                                    context,
                                    pinned
                                        ? 'Документ закреплён на обзоре.'
                                        : 'Документ откреплён от обзора.',
                                  );
                                } catch (e) {
                                  if (mounted) {
                                    showSnack(
                                      context,
                                      'Не удалось изменить закрепление: $e',
                                      error: true,
                                    );
                                  }
                                }
                              case 'reminder':
                                await _copyReminder(view);
                              case 'custody_out':
                                await _custodyOut(view);
                              case 'custody_back':
                                await _custodyBack(view);
                              case 'bundle_zip':
                                if (mounted && view.attachments.isNotEmpty) {
                                  await showDialog<void>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (_) => BundleExportDialog(
                                      view: view,
                                      redactions: _redactions,
                                      initialMode: 'zip',
                                    ),
                                  );
                                }
                              case 'delete':
                                await _delete(view);
                            }
                          },
                          itemBuilder: (ctx) => [
                            PopupMenuItem(
                              value: 'pin',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  isPinned
                                      ? Icons.push_pin_rounded
                                      : Icons.push_pin_outlined,
                                  size: 18,
                                ),
                                title: Text(
                                  isPinned
                                      ? 'Открепить от обзора'
                                      : 'Закрепить на обзоре',
                                ),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'copy_details',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.content_copy_outlined,
                                  size: 18,
                                ),
                                title: Text('Копировать реквизиты'),
                              ),
                            ),
                            const PopupMenuItem(
                              key: Key('doc-ask-ai-btn'),
                              value: 'ask_ai',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.psychology_outlined,
                                  size: 18,
                                ),
                                title: Text('Спросить ИИ'),
                              ),
                            ),
                            if (view.doc.docType == 'prescription' ||
                                view.doc.docType == 'correspondence')
                              const PopupMenuItem(
                                value: 'cover_letter',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    Icons.mail_outline_rounded,
                                    size: 18,
                                  ),
                                  title: Text(
                                    'Сформировать сопроводительное / ходатайство',
                                  ),
                                ),
                              ),
                            const PopupMenuItem(
                              value: 'reminder',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.notifications_active_outlined,
                                  size: 18,
                                ),
                                title: Text(
                                  'Напоминание исполнителю (копировать)',
                                ),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'clone',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.copy_all_rounded, size: 18),
                                title: Text('Дублировать документ'),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'version',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.history_rounded, size: 18),
                                title: Text('Новая версия (продление)'),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'snooze',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.snooze_rounded, size: 18),
                                title: Text('Перенести срок…'),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'snooze_reminder',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.notifications_paused_outlined,
                                  size: 18,
                                ),
                                title: Text('Отложить напоминание…'),
                              ),
                            ),
                            if (!view.isHandedOut)
                              const PopupMenuItem(
                                value: 'custody_out',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.logout_rounded, size: 18),
                                  title: Text('Выдать оригинал под контроль…'),
                                ),
                              ),
                            if (view.isHandedOut)
                              const PopupMenuItem(
                                value: 'custody_back',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    Icons.assignment_return_outlined,
                                    size: 18,
                                  ),
                                  title: Text('Вернуть оригинал на место'),
                                ),
                              ),
                            if (view.attachments.isNotEmpty)
                              const PopupMenuItem(
                                value: 'bundle_zip',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    Icons.folder_zip_outlined,
                                    size: 18,
                                  ),
                                  title: Text('Структурированный ZIP-пакет…'),
                                ),
                              ),
                            const PopupMenuItem(
                              key: Key('doc-smart-inspector-btn'),
                              value: 'smart_inspector',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.fact_check_outlined,
                                  size: 18,
                                ),
                                title: Text('Умный инспектор (ИИ)'),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'ai_draft_reply',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.edit_document,
                                  size: 18,
                                ),
                                title: Text('ИИ-возражение / ответ'),
                              ),
                            ),
                            if (view.doc.parentVersionId != null)
                              const PopupMenuItem(
                                value: 'ai_version_audit',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    Icons.compare_arrows_rounded,
                                    size: 18,
                                  ),
                                  title: Text('Аудит рисков версий (ИИ)'),
                                ),
                              ),
                            PopupMenuItem(
                              value: 'assign_asn',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(
                                  Icons.qr_code_2_rounded,
                                  size: 18,
                                ),
                                title: Text(
                                  view.doc.asnNumber == null
                                      ? 'Присвоить номер ASN'
                                      : AsnService.formatAsn(
                                          view.doc.asnNumber!,
                                        ),
                                ),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'privacy_tier',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.security_rounded,
                                  size: 18,
                                ),
                                title: Text('Уровень приватности для ИИ…'),
                              ),
                            ),
                            const PopupMenuDivider(),
                            const PopupMenuItem(
                              value: 'delete',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: DocRadarColors.trafficOverdue,
                                ),
                                title: Text(
                                  'Удалить в корзину',
                                  style: TextStyle(
                                    color: DocRadarColors.trafficOverdue,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          child: Container(
                            height: 40,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.more_horiz_rounded, size: 20),
                                const SizedBox(width: 4),
                                Text('Ещё', style: theme.textTheme.labelLarge),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _TrafficStrip(
                      view: view,
                      onOpenFiles: view.attachments.isNotEmpty
                          ? () => setState(() => _tab = 1)
                          : null,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      key: const Key('doc-v2-meta-strip'),
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          avatar: const Icon(Icons.qr_code_2_rounded, size: 15),
                          label: Text(
                            view.doc.asnNumber == null
                                ? '+ ASN'
                                : AsnService.formatAsn(view.doc.asnNumber!),
                            style: const TextStyle(fontSize: 12),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: _busy || view.doc.asnNumber != null
                              ? null
                              : () async {
                                  final asn = await controller
                                      .assignDocumentAsn(view.id);
                                  if (mounted) {
                                    showSnack(
                                      context,
                                      'Присвоен номер ${AsnService.formatAsn(asn)}.',
                                    );
                                  }
                                },
                        ),
                        ActionChip(
                          avatar: Icon(
                            switch (_privacyTier) {
                              AiPrivacyTier.airgappedLocalOnly =>
                                Icons.lock_outline_rounded,
                              AiPrivacyTier.piiRedactedCloud =>
                                Icons.shield_outlined,
                              AiPrivacyTier.openCloudAllowed =>
                                Icons.cloud_outlined,
                            },
                            size: 15,
                          ),
                          label: Text(
                            switch (_privacyTier) {
                              AiPrivacyTier.airgappedLocalOnly => 'Локально (Air-Gap)',
                              AiPrivacyTier.piiRedactedCloud => 'Обезличено ПДн',
                              AiPrivacyTier.openCloudAllowed => 'Открытое облако',
                            },
                            style: const TextStyle(fontSize: 12),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _showPrivacyTierDialog(view),
                        ),
                        ActionChip(
                          avatar: Icon(
                            _insight == null
                                ? Icons.fact_check_outlined
                                : Icons.verified_rounded,
                            size: 15,
                          ),
                          label: Text(
                            _insight == null
                                ? 'Умный инспектор'
                                : 'Инспектор ✓',
                            style: const TextStyle(fontSize: 12),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: _busy
                              ? null
                              : () async {
                                  final existing = _insight;
                                  if (existing != null) {
                                    await _showSmartInspectorDialog(existing);
                                    return;
                                  }
                                  setState(() => _busy = true);
                                  try {
                                    final ins = await controller
                                        .runSmartInspector(view);
                                    if (!mounted) return;
                                    setState(() => _insight = ins);
                                    await _showSmartInspectorDialog(ins);
                                  } catch (e) {
                                    if (mounted) {
                                      showSnack(context, '$e', error: true);
                                    }
                                  } finally {
                                    if (mounted) setState(() => _busy = false);
                                  }
                                },
                        ),
                      ],
                    ),
                    if (_insight != null) ...[
                      const SizedBox(height: 10),
                      () {
                        final ins = _insight!;
                        int dlCount = 0;
                        int riskCount = 0;
                        try {
                          dlCount =
                              (jsonDecode(ins.extractedDeadlinesJson) as List)
                                  .length;
                        } catch (_) {}
                        try {
                          riskCount =
                              (jsonDecode(ins.extractedRisksJson) as List)
                                  .length;
                        } catch (_) {}
                        return Container(
                          key: const Key('doc-insight-card'),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.fact_check_outlined,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Умный инспектор · сроков: $dlCount · рисков: $riskCount',
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        _showSmartInspectorDialog(ins),
                                    child: const Text('Подробнее'),
                                  ),
                                ],
                              ),
                              Text(
                                ins.summaryRu,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        );
                      }(),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (view.status != TrafficStatus.done &&
                            view.status != TrafficStatus.archived)
                          _QuickStatus(
                            icon: Icons.hourglass_top_rounded,
                            label: 'В работе',
                            active: view.status == TrafficStatus.inProgress,
                            color: DocRadarColors.trafficInProgress,
                            onTap: _busy
                                ? null
                                : () => _run(
                                    () => controller.repo.markinWork(view.id),
                                    okMessage: 'Статус: в работе.',
                                  ),
                          ),
                        if (view.status != TrafficStatus.done)
                          _QuickStatus(
                            icon: Icons.task_alt_rounded,
                            label: 'Исполнено',
                            active: false,
                            color: DocRadarColors.trafficOk,
                            onTap: _busy
                                ? null
                                : () async {
                                    await _run(
                                      () => controller.repo.markDone(view.id),
                                      okMessage: 'Отмечено как исполненное.',
                                      undoAction: () =>
                                          controller.repo.returnToWork(view.id),
                                    );
                                    if (mounted) {
                                      await _promptArchiveAfterCompletion(view);
                                    }
                                  },
                          ),
                        if (view.status != TrafficStatus.archived)
                          _QuickStatus(
                            icon: Icons.archive_outlined,
                            label: 'В архив',
                            active: false,
                            color: DocRadarColors.trafficNeutral,
                            onTap: _busy
                                ? null
                                : () => _run(
                                    () => controller.repo.archiveDocument(
                                      view.id,
                                    ),
                                    okMessage: 'Документ перемещён в архив.',
                                    undoAction: () =>
                                        controller.repo.returnToWork(view.id),
                                  ),
                          ),
                        if (view.doc.statusOverride != null &&
                            view.doc.statusOverride != 'in_progress')
                          _QuickStatus(
                            icon: Icons.restart_alt_rounded,
                            label: 'Вернуть в работу',
                            active: false,
                            color: DocRadarColors.petrol,
                            onTap: _busy
                                ? null
                                : () => _run(
                                    () => controller.repo.returnToWork(view.id),
                                    okMessage: 'Документ снова в работе.',
                                  ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          ChoiceChip(
                            label: Text(tabs[i]),
                            selected: i == tabIndex,
                            onSelected: (_) => setState(() => _tab = i),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    body,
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

class _TrafficStrip extends StatelessWidget {
  const _TrafficStrip({required this.view, this.onOpenFiles});
  final DocumentView view;
  final VoidCallback? onOpenFiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = AppScope.of(context);
    final today = controller.repo.today;
    final snoozeUntil = controller.reminderSnoozeUntil(view.id);
    final t = view.traffic;
    final color = view.status.color;
    final strong = statusForegroundColor(context, view.status);
    final primary = theme.colorScheme.primary;
    final due = view.effectiveDueDate;
    final unit = t.isWorkdaysMode ? 'раб. дн.' : 'дн.';
    String detail;
    if (t.perpetual) {
      detail = 'Бессрочный документ — срок не отслеживается';
    } else if (due == null) {
      detail = view.doc.docType == 'prescription' && view.actionItems.isNotEmpty
          ? 'Срок определяется ближайшим открытым пунктом предписания'
          : 'Срок не назначен — добавьте дату в карточке';
    } else if (view.status == TrafficStatus.done ||
        view.status == TrafficStatus.archived) {
      detail = 'Срок был: ${formatDateLongRu(due)}';
    } else if (t.daysLeft < 0) {
      detail =
          'Просрочено на ${-t.daysLeft} $unit · срок ${formatDateLongRu(due)}';
    } else {
      detail = 'Осталось ${t.daysLeft} $unit · срок ${formatDateLongRu(due)}';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          SoftIcon(icon: Icons.traffic_rounded, color: color, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Светофор: ${view.status.labelRu}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: strong,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                ),
                if (t.submitByDate != null &&
                    t.isActive &&
                    view.doc.leadTimeDays > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'Подать не позднее ${formatDateLongRu(t.submitByDate!)} (запас ${view.doc.leadTimeDays} ${pluralRu(view.doc.leadTimeDays, 'день', 'дня', 'дней')})${t.submissionWindowTriggered ? ' · окно подачи открыто' : ''}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: t.submissionWindowTriggered
                            ? statusForegroundColor(
                                context,
                                TrafficStatus.warning,
                              )
                            : primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (snoozeUntil != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        Icon(
                          Icons.notifications_paused_outlined,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Напоминания отложены до ${formatDateTime(snoozeUntil)}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (view.isHandedOut)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'Оригинал выдан${(view.doc.custodyHolder ?? '').trim().isEmpty ? '' : ': ${view.doc.custodyHolder!.trim()}'}${view.custodyReturnDate == null ? '' : ' · вернуть до ${formatDate(view.custodyReturnDate!)}'}${view.isCustodyReturnOverdue(today) ? ' · возврат просрочен' : ''}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: view.isCustodyReturnOverdue(today)
                            ? statusForegroundColor(
                                context,
                                TrafficStatus.overdue,
                              )
                            : primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (onOpenFiles != null)
            TextButton(
              onPressed: onOpenFiles,
              child: Text('Файлы (${view.attachments.length})'),
            ),
        ],
      ),
    );
  }
}

class _QuickStatus extends StatelessWidget {
  const _QuickStatus({
    required this.icon,
    required this.label,
    required this.active,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool active;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        foregroundColor: active ? color : theme.colorScheme.onSurface,
        backgroundColor: active ? color.withValues(alpha: 0.1) : null,
        side: BorderSide(
          color: active ? color : theme.colorScheme.outlineVariant,
        ),
        visualDensity: VisualDensity.compact,
      ),
      icon: Icon(active ? Icons.radio_button_checked_rounded : icon, size: 17),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }
}

// -----------------------------------------------------------------------------
// Action items (prescription clauses)
// -----------------------------------------------------------------------------

class _ActionItemsTab extends StatelessWidget {
  const _ActionItemsTab({required this.view});
  final DocumentView view;

  Future<void> _editItem(BuildContext context, {ActionItem? item}) async {
    final controller = AppScope.read(context);
    final result = await showDialog<_ActionItemInput>(
      context: context,
      builder: (_) => _ActionItemDialog(
        item: item,
        nextNumber:
            '${view.actionItems.where((a) => a.isDeleted == 0).length + 1}',
        defaultDue:
            view.effectiveDueDate ??
            dateOnly(DateTime.now()).add(const Duration(days: 30)),
      ),
    );
    if (result == null || !context.mounted) return;
    try {
      if (item == null) {
        await controller.repo.addActionItem(
          view.id,
          itemNumber: result.itemNumber,
          description: result.description,
          assignee: result.assignee,
          dueDate: result.dueDate,
          notes: result.notes,
        );
      } else {
        await controller.repo.updateActionItem(
          item.id,
          itemNumber: result.itemNumber,
          description: result.description,
          assignee: result.assignee,
          dueDate: result.dueDate,
          notes: result.notes,
        );
      }
      await controller.refresh();
      if (context.mounted)
        showSnack(
          context,
          item == null ? 'Пункт добавлен.' : 'Пункт сохранён.',
        );
    } catch (e) {
      if (context.mounted)
        showSnack(context, 'Не удалось сохранить пункт: $e', error: true);
    }
  }

  Future<void> _pasteItems(BuildContext context) async {
    final controller = AppScope.read(context);
    final result = await showDialog<_BulkPasteInput>(
      context: context,
      builder: (_) => _BulkPasteDialog(
        defaultDue:
            view.effectiveDueDate ??
            dateOnly(DateTime.now()).add(const Duration(days: 30)),
      ),
    );
    if (result == null || !context.mounted) return;
    try {
      final added = await controller.repo.addActionItemsBulk(
        view.id,
        result.raw,
        defaultDue: result.dueDate,
        assignee: result.assignee.isEmpty ? null : result.assignee,
      );
      await controller.refresh();
      if (context.mounted)
        showSnack(
          context,
          added.isEmpty
              ? 'Не удалось распознать пункты — вставьте текст построчно.'
              : 'Добавлено пунктов: ${added.length}.',
          error: added.isEmpty,
        );
    } catch (e) {
      if (context.mounted)
        showSnack(context, 'Не удалось добавить пункты: $e', error: true);
    }
  }

  Future<void> _toggle(BuildContext context, ActionItem item) async {
    final controller = AppScope.read(context);
    final turningDone = item.status != 'done';
    await controller.repo.setActionItemStatus(
      item.id,
      item.status == 'done' ? 'pending' : 'done',
    );
    await controller.refresh();
    if (turningDone && context.mounted) {
      showUndoSnack(context, 'Пункт отмечен исполненным.', () async {
        try {
          await controller.repo.setActionItemStatus(item.id, 'pending');
          await controller.refresh();
        } catch (_) {}
      });
    }
  }

  Future<void> _delete(BuildContext context, ActionItem item) async {
    final ok = await confirmAction(
      context,
      title: 'Удалить пункт?',
      message: 'Пункт «${item.description}» будет удалён из предписания.',
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final controller = AppScope.read(context);
    await controller.repo.deleteActionItem(item.id);
    await controller.refresh();
    if (context.mounted) {
      showUndoSnack(context, 'Пункт удалён.', () async {
        try {
          await controller.repo.restoreActionItem(item.id);
          await controller.refresh();
        } catch (_) {}
      });
    }
  }

  Future<void> _extend(BuildContext context, ActionItem item) async {
    final controller = AppScope.read(context);
    final currentDue = msToDate(item.dueDate) ?? dateOnly(DateTime.now());
    final result = await showDialog<_ExtendDeadlineInput>(
      context: context,
      builder: (_) => _ExtendDeadlineDialog(currentDue: currentDue),
    );
    if (result == null || !context.mounted) return;
    File? proofFile;
    try {
      if (result.proofBytes != null && result.proofName != null) {
        proofFile = await writeScratchFile(
          result.proofName!,
          result.proofBytes!,
        );
      }
      await controller.repo.extendActionItemDeadline(
        item.id,
        result.newDue,
        reason: result.reason.isEmpty ? null : result.reason,
        proofFile: proofFile,
      );
      await controller.refresh();
      if (context.mounted)
        showSnack(
          context,
          'Срок пункта продлён до ${formatDate(result.newDue)}.',
        );
    } catch (e) {
      if (context.mounted)
        showSnack(context, 'Не удалось продлить срок: $e', error: true);
    } finally {
      if (proofFile != null) {
        try {
          if (proofFile.existsSync()) await proofFile.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _attachProof(BuildContext context, ActionItem item) async {
    final picked = await pickFilesInteractive(
      dialogTitle: 'Доказательство исполнения пункта',
    );
    if (picked.files.isEmpty || !context.mounted) return;
    final controller = AppScope.read(context);
    try {
      for (final f in picked.files) {
        await controller.repo.addProofToActionItem(view.id, item.id, f);
      }
      await controller.refresh();
      if (context.mounted)
        showSnack(context, 'Доказательство прикреплено к пункту.');
    } catch (e) {
      if (context.mounted)
        showSnack(context, 'Не удалось прикрепить файл: $e', error: true);
    } finally {
      await picked.disposeTemporary();
    }
  }

  Future<void> _submitAll(BuildContext context) async {
    final controller = AppScope.read(context);
    final open = view.actionItems
        .where((a) => a.isDeleted == 0 && a.status != 'done')
        .toList();
    if (open.isEmpty) return;
    final ok = await confirmAction(
      context,
      title: 'Отметить всё исполненным?',
      message:
          'Открытых пунктов: ${open.length}. Все они будут отмечены как выполненные, а документ — как исполненный.',
      confirmLabel: 'Отметить всё',
    );
    if (!ok || !context.mounted) return;
    for (final item in open) {
      await controller.repo.setActionItemStatus(item.id, 'done');
    }
    await controller.repo.markDone(view.id);
    await controller.refresh();
    if (context.mounted)
      showSnack(context, 'Все пункты отмечены исполненными.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = view.actionItems.where((a) => a.isDeleted == 0).toList()
      ..sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.dueDate.compareTo(b.dueDate);
      });
    final open = items.where((a) => a.status != 'done').length;
    final today = AppScope.of(context).repo.today;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: 'Пункты предписания · ${items.length}',
          subtitle: items.isEmpty
              ? 'Добавьте пункты с отдельными сроками — ближайший открытый срок станет сроком предписания'
              : 'Исполнено ${items.length - open} из ${items.length}${open > 0 ? ' · открытых: $open' : ' · все пункты выполнены'}',
          icon: Icons.checklist_rounded,
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (open > 0)
                OutlinedButton.icon(
                  onPressed: () => _submitAll(context),
                  icon: const Icon(Icons.done_all_rounded, size: 17),
                  label: const Text('Исполнить всё'),
                ),
              OutlinedButton.icon(
                onPressed: () => _pasteItems(context),
                icon: const Icon(Icons.content_paste_go_rounded, size: 17),
                label: const Text('Вставить списком'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _editItem(context),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Добавить пункт'),
              ),
            ],
          ),
          child: items.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: EmptyState(
                    icon: Icons.playlist_add_rounded,
                    title: 'Пунктов пока нет',
                    message: 'Внесите требования предписания: у каждого пункта может быть свой срок, ответственный и примечание.',
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      _ActionItemRow(
                        item: items[i],
                        today: today,
                        proofs: view
                            .attachmentsForItem(items[i].id)
                            .where((a) => a.isDeleted == 0)
                            .toList(),
                        onToggle: () => _toggle(context, items[i]),
                        onEdit: () => _editItem(context, item: items[i]),
                        onExtend: () => _extend(context, items[i]),
                        onAttachProof: () => _attachProof(context, items[i]),
                        onDelete: () => _delete(context, items[i]),
                      ),
                      if (i < items.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(
              Icons.info_outline_rounded,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Пункты с истёкшим сроком не делают предписание «просроченным», если выбран другой ближайший срок; однако они подсвечиваются красным. Пункты входят в PDF-пакет в режиме предписания.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ActionItemRow extends StatelessWidget {
  const _ActionItemRow({
    required this.item,
    required this.today,
    required this.onToggle,
    required this.onEdit,
    required this.onExtend,
    required this.onAttachProof,
    required this.onDelete,
    this.proofs = const [],
  });
  final ActionItem item;
  final DateTime today;
  final List<Attachment> proofs;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onExtend;
  final VoidCallback onAttachProof;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = item.status == 'done';
    final due = msToDate(item.dueDate);
    final days = due == null
        ? null
        : dateOnly(due).difference(dateOnly(today)).inDays;
    final color = done
        ? DocRadarColors.trafficNeutral
        : (days == null
              ? DocRadarColors.trafficNeutral
              : (days < 0
                    ? DocRadarColors.trafficOverdue
                    : (days <= 3
                          ? DocRadarColors.trafficCritical
                          : (days <= 7
                                ? DocRadarColors.trafficWarning
                                : DocRadarColors.trafficOk))));
    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(value: done, onChanged: (_) => onToggle()),
            const SizedBox(width: 4),
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                item.itemNumber ?? '•',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.description,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                      decoration: done ? TextDecoration.lineThrough : null,
                      color: done ? theme.colorScheme.onSurfaceVariant : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (due != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.event_rounded, size: 13, color: color),
                            const SizedBox(width: 4),
                            Text(
                              done
                                  ? 'срок был ${formatDate(due)}'
                                  : 'до ${formatDate(due)}${days != null ? (days < 0 ? ' · просрочен на ${-days} ${pluralRu(-days, 'день', 'дня', 'дней')}' : ' · ${daysLeftRu(days)}') : ''}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: color,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      if (item.originalDueDate != null &&
                          item.originalDueDate != item.dueDate)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.redo_rounded,
                              size: 13,
                              color: DocRadarColors.petrol,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'продлён с ${formatDate(msToDate(item.originalDueDate))}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: DocRadarColors.petrol,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      if ((item.assignee ?? '').trim().isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.person_outline_rounded,
                              size: 13,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              item.assignee!.trim(),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      if ((item.notes ?? '').trim().isNotEmpty)
                        Text(
                          item.notes!.trim(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      if (proofs.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.fact_check_outlined,
                              size: 13,
                              color: DocRadarColors.petrol,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'доказательств: ${proofs.length}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: DocRadarColors.petrol,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Прикрепить доказательство',
              visualDensity: VisualDensity.compact,
              onPressed: onAttachProof,
              icon: const Icon(Icons.attach_file_rounded, size: 18),
            ),
            IconButton(
              tooltip: 'Продлить срок',
              visualDensity: VisualDensity.compact,
              onPressed: onExtend,
              icon: const Icon(Icons.more_time_rounded, size: 19),
            ),
            IconButton(
              tooltip: done ? 'Вернуть в работу' : 'Отметить исполненным',
              visualDensity: VisualDensity.compact,
              onPressed: onToggle,
              icon: Icon(
                done ? Icons.undo_rounded : Icons.check_circle_outline_rounded,
                size: 20,
                color: done
                    ? theme.colorScheme.onSurfaceVariant
                    : DocRadarColors.trafficOk,
              ),
            ),
            IconButton(
              tooltip: 'Изменить пункт',
              visualDensity: VisualDensity.compact,
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 18),
            ),
            IconButton(
              tooltip: 'Удалить пункт',
              visualDensity: VisualDensity.compact,
              onPressed: onDelete,
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BulkPasteInput {
  const _BulkPasteInput({
    required this.raw,
    required this.dueDate,
    required this.assignee,
  });
  final String raw;
  final DateTime dueDate;
  final String assignee;
}

class _BulkPasteDialog extends StatefulWidget {
  const _BulkPasteDialog({required this.defaultDue});
  final DateTime defaultDue;

  @override
  State<_BulkPasteDialog> createState() => _BulkPasteDialogState();
}

class _BulkPasteDialogState extends State<_BulkPasteDialog> {
  final _raw = TextEditingController();
  final _assignee = TextEditingController();
  late DateTime _due;

  @override
  void initState() {
    super.initState();
    _due = widget.defaultDue;
  }

  @override
  void dispose() {
    _raw.dispose();
    _assignee.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Вставить пункты списком'),
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Вставьте текст из буфера — каждая строка станет отдельным пунктом. Номер в начале строки («1.» / «1)» / «п. 1») и дата в конце («до 25.12.2026» или «25.12.2026») распознаются автоматически.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _raw,
              autofocus: true,
              maxLines: 8,
              minLines: 5,
              decoration: const InputDecoration(
                labelText: 'Пункты предписания',
                alignLabelWithHint: true,
                hintText: '1. Устранить нарушение — до 25.12.2026\n2. Представить акт проверки',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      final picked = await pickDateRu(
                        context,
                        initial: _due,
                        helpText: 'Срок по умолчанию для пунктов без даты',
                      );
                      if (picked != null && mounted)
                        setState(() => _due = picked);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Срок по умолчанию',
                        prefixIcon: Icon(Icons.event_rounded, size: 18),
                      ),
                      child: Text(formatDate(_due)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _assignee,
                    decoration: const InputDecoration(
                      labelText: 'Ответственный',
                      prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: () {
            if (_raw.text.trim().isEmpty) return;
            Navigator.of(context).pop(
              _BulkPasteInput(
                raw: _raw.text,
                dueDate: _due,
                assignee: _assignee.text.trim(),
              ),
            );
          },
          icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
          label: const Text('Добавить'),
        ),
      ],
    );
  }
}

class _ExtendDeadlineInput {
  const _ExtendDeadlineInput({
    required this.newDue,
    required this.reason,
    this.proofName,
    this.proofBytes,
  });
  final DateTime newDue;
  final String reason;
  final String? proofName;
  final Uint8List? proofBytes;
}

class _ExtendDeadlineDialog extends StatefulWidget {
  const _ExtendDeadlineDialog({required this.currentDue});
  final DateTime currentDue;

  @override
  State<_ExtendDeadlineDialog> createState() => _ExtendDeadlineDialogState();
}

class _ExtendDeadlineDialogState extends State<_ExtendDeadlineDialog> {
  final _reason = TextEditingController();
  late DateTime _newDue;
  String? _proofName;
  Uint8List? _proofBytes;

  @override
  void initState() {
    super.initState();
    _newDue = widget.currentDue.add(const Duration(days: 14));
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pickProof() async {
    final res = await pickAndReadFile(
      dialogTitle: 'Файл ходатайства о продлении (необязательно)',
    );
    if (res == null || !mounted) return;
    setState(() {
      _proofName = res.$1;
      _proofBytes = res.$2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Продлить срок пункта'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Текущий срок: ${formatDateLongRu(widget.currentDue)}. Исходный срок сохранится в истории пункта.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final picked = await pickDateRu(
                  context,
                  initial: _newDue,
                  helpText: 'Новый срок исполнения пункта',
                );
                if (picked != null && mounted) setState(() => _newDue = picked);
              },
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Новый срок *',
                  prefixIcon: Icon(Icons.event_available_rounded, size: 18),
                ),
                child: Text(formatDateLongRu(_newDue)),
              ),
            ),
            if (!_newDue.isAfter(widget.currentDue))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Новый срок должен быть позже текущего.',
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontSize: 12.5,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _reason,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Причина / реквизиты ходатайства',
                hintText: 'например, ходатайство № 12 от 01.12.2026',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pickProof,
              icon: const Icon(Icons.attach_file_rounded, size: 17),
              label: Text(
                _proofName == null
                    ? 'Приложить ходатайство (необязательно)'
                    : 'Ходатайство: $_proofName',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: _newDue.isAfter(widget.currentDue)
              ? () => Navigator.of(context).pop(
                  _ExtendDeadlineInput(
                    newDue: _newDue,
                    reason: _reason.text.trim(),
                    proofName: _proofName,
                    proofBytes: _proofBytes,
                  ),
                )
              : null,
          icon: const Icon(Icons.more_time_rounded, size: 18),
          label: const Text('Продлить'),
        ),
      ],
    );
  }
}

class _ActionItemInput {
  const _ActionItemInput({
    required this.itemNumber,
    required this.description,
    required this.assignee,
    required this.dueDate,
    required this.notes,
  });
  final String itemNumber;
  final String description;
  final String assignee;
  final DateTime dueDate;
  final String notes;
}

class _ActionItemDialog extends StatefulWidget {
  const _ActionItemDialog({
    this.item,
    required this.nextNumber,
    required this.defaultDue,
  });
  final ActionItem? item;
  final String nextNumber;
  final DateTime defaultDue;

  @override
  State<_ActionItemDialog> createState() => _ActionItemDialogState();
}

class _ActionItemDialogState extends State<_ActionItemDialog> {
  late final TextEditingController _number;
  late final TextEditingController _description;
  late final TextEditingController _assignee;
  late final TextEditingController _notes;
  late DateTime _due;
  String? _error;

  @override
  void initState() {
    super.initState();
    final it = widget.item;
    _number = TextEditingController(text: it?.itemNumber ?? widget.nextNumber);
    _description = TextEditingController(text: it?.description ?? '');
    _assignee = TextEditingController(text: it?.assignee ?? '');
    _notes = TextEditingController(text: it?.notes ?? '');
    _due = msToDate(it?.dueDate) ?? widget.defaultDue;
  }

  @override
  void dispose() {
    _number.dispose();
    _description.dispose();
    _assignee.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editing = widget.item != null;
    return AlertDialog(
      title: Text(editing ? 'Пункт предписания' : 'Новый пункт предписания'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _number,
                      decoration: const InputDecoration(labelText: '№ п/п'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        final picked = await pickDateRu(
                          context,
                          initial: _due,
                          helpText: 'Срок исполнения пункта',
                        );
                        if (picked != null && mounted)
                          setState(() => _due = picked);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Срок исполнения *',
                          prefixIcon: Icon(Icons.event_rounded, size: 18),
                        ),
                        child: Text(formatDate(_due)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                autofocus: true,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Требование / описание *',
                  alignLabelWithHint: true,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _assignee,
                decoration: const InputDecoration(
                  labelText: 'Ответственный',
                  prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Примечание (что приложить, куда подать)',
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: () {
            if (_description.text.trim().isEmpty) {
              setState(() => _error = 'Опишите требование пункта.');
              return;
            }
            Navigator.of(context).pop(
              _ActionItemInput(
                itemNumber: _number.text.trim(),
                description: _description.text.trim(),
                assignee: _assignee.text.trim(),
                dueDate: _due,
                notes: _notes.text.trim(),
              ),
            );
          },
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text(editing ? 'Сохранить' : 'Добавить'),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Links, versions, audit
// -----------------------------------------------------------------------------

class _LinksAndHistoryTab extends StatelessWidget {
  const _LinksAndHistoryTab({
    required this.view,
    required this.audit,
    required this.onDuplicate,
    required this.onNewVersion,
    required this.onChanged,
  });
  final DocumentView view;
  final List<AuditEntry> audit;
  final VoidCallback onDuplicate;
  final VoidCallback onNewVersion;
  final VoidCallback onChanged;

  Future<void> _addLink(BuildContext context) async {
    final result = await showDialog<({String targetId, String linkType})>(
      context: context,
      builder: (_) => _AddLinkDialog(current: view),
    );
    if (result == null || !context.mounted) return;
    final controller = AppScope.read(context);
    try {
      await controller.repo.addLink(
        sourceDocId: view.id,
        targetDocId: result.targetId,
        linkType: result.linkType,
      );
      await controller.refresh();
      onChanged();
      if (context.mounted) showSnack(context, 'Связь добавлена.');
    } catch (e) {
      if (context.mounted)
        showSnack(context, 'Не удалось добавить связь: $e', error: true);
    }
  }

  Future<void> _removeLink(BuildContext context, DocumentLink link) async {
    final controller = AppScope.read(context);
    await controller.repo.removeLink(link.id);
    await controller.refresh();
    onChanged();
  }

  Future<void> _openOcrDiff(BuildContext context) async {
    final controller = AppScope.read(context);
    final texts = await controller.versionOcrTexts(view.id);
    if (!context.mounted) return;
    if (texts == null) {
      showSnack(context, 'У документа нет предыдущей версии.', error: true);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) =>
          _OcrDiffDialog(oldText: texts.oldText, newText: texts.newText),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final links = view.links;

    return AdaptiveTwoPane(
      breakpoint: 1040,
      leftFlex: 5,
      rightFlex: 6,
      left: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionCard(
            title: 'Связи между документами · ${links.length}',
            subtitle: 'Основания, ответы, дополнения и предыдущие версии',
            icon: Icons.hub_outlined,
            trailing: FilledButton.tonalIcon(
              onPressed: () => _addLink(context),
              icon: const Icon(Icons.add_link_rounded, size: 17),
              label: const Text('Добавить'),
            ),
            child: links.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: EmptyState(
                      icon: Icons.hub_outlined,
                      title: 'Связей пока нет',
                      message: 'Свяжите предписание с ответом или письмо с основанием — переходы будут доступны из обеих карточек.',
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < links.length; i++) ...[
                        _LinkRow(
                          view: view,
                          link: links[i],
                          onTap: (targetId) => context.go('/doc/$targetId'),
                          onRemove: () => _removeLink(context, links[i]),
                        ),
                        if (i < links.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Версии и дубликаты',
            subtitle: 'Для периодических документов: новая версия архивирует предыдущую',
            icon: Icons.history_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (view.doc.parentVersionId != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () =>
                          context.go('/doc/${view.doc.parentVersionId}'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.history_rounded, size: 17),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Предыдущая версия: ${controller.viewById(view.doc.parentVersionId!)?.title ?? view.doc.parentVersionId!}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (view.doc.parentVersionId != null)
                      FilledButton.tonalIcon(
                        onPressed: () => _openOcrDiff(context),
                        icon: const Icon(
                          Icons.compare_arrows_rounded,
                          size: 17,
                        ),
                        label: const Text('Сравнить с прошлой версией'),
                      ),
                    OutlinedButton.icon(
                      onPressed: onDuplicate,
                      icon: const Icon(Icons.content_copy_rounded, size: 17),
                      label: const Text('Дублировать'),
                    ),
                    OutlinedButton.icon(
                      onPressed: onNewVersion,
                      icon: const Icon(
                        Icons.library_add_check_outlined,
                        size: 17,
                      ),
                      label: const Text('Новая версия'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Новая версия получает те же реквизиты с новыми датами выдачи и срока; старая версия остаётся в архиве и связывается с новой. Вложения в новую версию добавляются отдельно.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Хранение оригинала',
            icon: Icons.inventory_2_outlined,
            child: Column(
              children: [
                InfoRow(
                  label: 'Статус',
                  value: custodyStatusTitle(view.doc.custodyStatus),
                  icon: Icons.flag_outlined,
                ),
                InfoRow(
                  label: 'У кого находится',
                  value: (view.doc.custodyHolder ?? '').trim().isEmpty
                      ? '—'
                      : view.doc.custodyHolder!.trim(),
                  icon: Icons.person_search_outlined,
                ),
                InfoRow(
                  label: 'Место хранения',
                  value: view.locationLabel,
                  icon: Icons.place_outlined,
                ),
                if (msToDate(view.doc.custodyGivenAt) != null)
                  InfoRow(
                    label: 'Передан',
                    value: formatDate(msToDate(view.doc.custodyGivenAt)!),
                    icon: Icons.logout_rounded,
                  ),
                if (msToDate(view.doc.custodyReturnDue) != null)
                  InfoRow(
                    label: 'Ожидаемый возврат',
                    value: formatDate(msToDate(view.doc.custodyReturnDue)!),
                    icon: Icons.event_repeat_rounded,
                  ),
              ],
            ),
          ),
        ],
      ),
      right: SectionCard(
        title: 'История и журнал аудита · ${audit.length}',
        subtitle: 'Каждое изменение хранится локально с отметкой времени и устройства; комментарии добавляются в конец журнала',
        icon: Icons.timeline_rounded,
        trailing: TextButton.icon(
          onPressed: () => _addComment(context),
          icon: const Icon(Icons.add_comment_outlined, size: 17),
          label: const Text('Комментарий'),
        ),
        child: audit.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: EmptyState(
                  icon: Icons.timeline_rounded,
                  title: 'Событий пока нет',
                  message: 'Здесь появятся создания, изменения статусов, загрузки файлов и экспорт.',
                ),
              )
            : Column(
                children: [
                  for (final e in audit)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Builder(
                        builder: (context) {
                          final t = DateTime.fromMillisecondsSinceEpoch(
                            e.createdAt,
                          );
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SoftIcon(
                                icon: _auditIcon(e.eventType),
                                size: 32,
                                color: _auditColor(e.eventType),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      VaultRepository.auditLabel(e.eventType),
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    if (_auditDetail(e.payloadJson).isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          _auditDetail(e.payloadJson),
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                                height: 1.3,
                                              ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    formatDate(t),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${twoDigits(t.hour)}:${twoDigits(t.minute)}',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _addComment(BuildContext context) async {
    final ctrl = TextEditingController();
    final controller = AppScope.read(context);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Добавить комментарий'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            maxLines: 4,
            minLines: 2,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'Комментарий к документу',
              hintText: 'Например: оригинал передан в бухгалтерию, ожидается ответ до пятницы',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (text == null || text.isEmpty || !context.mounted) return;
    try {
      await controller.addDocumentComment(view.id, text);
      onChanged();
      if (context.mounted) showSnack(context, 'Комментарий добавлен в журнал.');
    } catch (e) {
      if (context.mounted)
        showSnack(context, 'Не удалось добавить комментарий: $e', error: true);
    }
  }

  static IconData _auditIcon(String type) => switch (type) {
    'created' || 'received' => Icons.add_circle_outline_rounded,
    'updated' => Icons.edit_outlined,
    'deleted' => Icons.delete_outline_rounded,
    'restored' => Icons.restore_rounded,
    'status_changed' => Icons.flag_outlined,
    'due_date_changed' => Icons.event_rounded,
    'attachment_added' => Icons.attach_file_rounded,
    'attachment_removed' => Icons.remove_circle_outline_rounded,
    'ocr_done' => Icons.document_scanner_outlined,
    'item_added' || 'item_done' || 'item_reopened' => Icons.checklist_rounded,
    'linked' => Icons.hub_outlined,
    'exported' => Icons.picture_as_pdf_rounded,
    'redactions_changed' => Icons.visibility_off_rounded,
    'comment' => Icons.chat_bubble_outline_rounded,
    _ => Icons.circle_outlined,
  };

  static Color _auditColor(String type) => switch (type) {
    'deleted' || 'item_reopened' => DocRadarColors.trafficOverdue,
    'exported' || 'created' || 'received' => DocRadarColors.petrol,
    'item_done' || 'status_changed' => DocRadarColors.trafficOk,
    _ => DocRadarColors.trafficNeutral,
  };

  static String _auditDetail(String payloadJson) {
    try {
      final map = jsonDecode(payloadJson);
      if (map is! Map || map.isEmpty) return '';
      final parts = <String>[];
      map.forEach((k, v) {
        final value = v?.toString() ?? '';
        if (value.isEmpty) return;
        final key = switch (k.toString()) {
          'filename' => 'файл',
          'due' => 'срок',
          'due_date' => 'новый срок',
          'status' => 'статус',
          'description' => 'пункт',
          'role' => 'роль',
          'format' => 'формат',
          'pages' => 'страниц',
          'size' => 'байт',
          'link_type' => 'тип связи',
          'attachments' => 'вложений с зонами',
          'text' => 'комментарий',
          _ => k.toString(),
        };
        parts.add('$key: $value');
      });
      return parts.join(' · ');
    } catch (_) {
      return '';
    }
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.view,
    required this.link,
    required this.onTap,
    required this.onRemove,
  });
  final DocumentView view;
  final DocumentLink link;
  final ValueChanged<String> onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final outgoing = link.sourceDocId == view.id;
    final otherId = outgoing ? link.targetDocId : link.sourceDocId;
    final other = controller.viewById(otherId);
    final typeLabel = linkTypeLabels[link.linkType] ?? link.linkType;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: other == null ? null : () => onTap(otherId),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Row(
          children: [
            SoftIcon(
              icon: outgoing
                  ? Icons.subdirectory_arrow_right_rounded
                  : Icons.subdirectory_arrow_left_rounded,
              size: 34,
              color: other?.status.color ?? DocRadarColors.trafficNeutral,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    other?.title ?? 'Документ недоступен',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${outgoing ? 'От этого документа' : 'К этому документу'} · $typeLabel${other != null ? ' · ${other.status.labelRu}' : ''}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Удалить связь',
              onPressed: onRemove,
              icon: Icon(
                Icons.link_off_rounded,
                size: 19,
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddLinkDialog extends StatefulWidget {
  const _AddLinkDialog({required this.current});
  final DocumentView current;

  @override
  State<_AddLinkDialog> createState() => _AddLinkDialogState();
}

class _AddLinkDialogState extends State<_AddLinkDialog> {
  final _search = TextEditingController();
  String? _targetId;
  String _linkType = 'related';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final q = _search.text.trim().toLowerCase();
    final candidates = controller.visibleViews
        .where(
          (v) =>
              v.id != widget.current.id && !v.isInbox && v.doc.isDeleted == 0,
        )
        .where(
          (v) =>
              q.isEmpty ||
              '${v.title} ${v.doc.docNumber ?? ''} ${v.doc.issuer ?? ''}'
                  .toLowerCase()
                  .contains(q),
        )
        .take(60)
        .toList();
    return AlertDialog(
      title: const Text('Связать документ'),
      content: SizedBox(
        width: 520,
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _linkType,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Тип связи'),
              items: [
                for (final e in linkTypeLabels.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _linkType = v ?? 'related'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _search,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Поиск документа',
                prefixIcon: Icon(Icons.search_rounded, size: 18),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: candidates.isEmpty
                  ? const Center(
                      child: Text(
                        'Подходящих документов не найдено',
                        style: TextStyle(fontSize: 13),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final v in candidates)
                          ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            selected: _targetId == v.id,
                            selectedTileColor: theme.colorScheme.primary
                                .withValues(alpha: 0.1),
                            leading: Icon(
                              docTypeIconData(v.doc.docType),
                              color: v.status.color,
                              size: 20,
                            ),
                            title: Text(
                              v.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${v.docTypeRu}${(v.doc.docNumber ?? '').isNotEmpty ? ' · № ${v.doc.docNumber}' : ''} · ${v.status.labelRu}',
                              style: theme.textTheme.labelSmall,
                            ),
                            trailing: _targetId == v.id
                                ? Icon(
                                    Icons.check_circle_rounded,
                                    color: theme.colorScheme.primary,
                                    size: 20,
                                  )
                                : null,
                            onTap: () => setState(() => _targetId = v.id),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: _targetId == null
              ? null
              : () =>
                    Navigator.of(context)
                        .pop((targetId: _targetId!, linkType: _linkType)),
          icon: const Icon(Icons.link_rounded, size: 18),
          label: const Text('Связать'),
        ),
      ],
    );
  }
}

class _NewVersionDialog extends StatefulWidget {
  const _NewVersionDialog({required this.view});
  final DocumentView view;

  @override
  State<_NewVersionDialog> createState() => _NewVersionDialogState();
}

class _NewVersionDialogState extends State<_NewVersionDialog> {
  late DateTime _issue;
  late DateTime _due;

  @override
  void initState() {
    super.initState();
    final today = dateOnly(DateTime.now());
    _issue = today;
    final oldIssue = widget.view.issueDate;
    final oldDue = widget.view.effectiveDueDate;
    final ctrl = widget.view;
    if (oldIssue != null && oldDue != null && oldDue.isAfter(oldIssue)) {
      _due = today.add(oldDue.difference(oldIssue));
    } else if (ctrl.doc.workdaysCount != null &&
        ctrl.doc.workdaysCount! > 0 &&
        ctrl.doc.deadlineMode == 'workdays') {
      _due = _issue.add(Duration(days: ctrl.doc.workdaysCount!));
    } else {
      _due = today.add(const Duration(days: 30));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Новая версия документа'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Будет создана новая карточка «${widget.view.title}» с сегодняшней датой выдачи. Текущая версия останется в архиве и будет связана с новой.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final picked = await pickDateRu(
                  context,
                  initial: _issue,
                  helpText: 'Дата выдачи новой версии',
                );
                if (picked != null && mounted) setState(() => _issue = picked);
              },
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Дата выдачи новой версии',
                  prefixIcon: Icon(Icons.event_rounded, size: 18),
                ),
                child: Text(formatDateLongRu(_issue)),
              ),
            ),
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final picked = await pickDateRu(
                  context,
                  initial: _due,
                  helpText: 'Новый срок исполнения',
                );
                if (picked != null && mounted) setState(() => _due = picked);
              },
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Новый срок исполнения',
                  prefixIcon: Icon(Icons.schedule_rounded, size: 18),
                ),
                child: Text(formatDateLongRu(_due)),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: _due.isBefore(_issue)
              ? null
              : () => Navigator.of(context).pop((issue: _issue, due: _due)),
          icon: const Icon(Icons.library_add_check_outlined, size: 18),
          label: const Text('Создать версию'),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Reminder target / close correspondence / recurring done dialogs
// -----------------------------------------------------------------------------

class _ReminderTargetDialog extends StatelessWidget {
  const _ReminderTargetDialog({required this.view});
  final DocumentView view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = view.actionItems.where((a) => a.isDeleted == 0).toList()
      ..sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.dueDate.compareTo(b.dueDate);
      });
    return SimpleDialog(
      title: const Text('Напоминание исполнителю'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            'Выберите, по какому сроку подготовить текст напоминания — он будет скопирован в буфер обмена.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, -1),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(docTypeIconData(view.doc.docType), size: 20),
            title: Text(
              'Документ целиком: ${view.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text('Срок: ${formatDate(view.effectiveDueDate)}'),
          ),
        ),
        for (var i = 0; i < items.length; i++)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, i),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.checklist_rounded, size: 20),
              title: Text(
                '${(items[i].itemNumber ?? '').trim().isEmpty ? 'Пункт' : 'Пункт ${items[i].itemNumber}'}: ${items[i].description}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                'Срок: ${formatDate(msToDate(items[i].dueDate))}${(items[i].assignee ?? '').trim().isEmpty ? '' : ' · ${items[i].assignee!.trim()}'}',
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
          ),
        ),
      ],
    );
  }
}

class _CloseCorrespondenceInput {
  const _CloseCorrespondenceInput({
    required this.outgoingNumber,
    required this.sentDate,
    required this.method,
    required this.trackNumber,
    required this.comment,
    this.responseName,
    this.responseBytes,
    this.receiptName,
    this.receiptBytes,
  });
  final String outgoingNumber;
  final DateTime sentDate;
  final String method;
  final String trackNumber;
  final String comment;
  final String? responseName;
  final Uint8List? responseBytes;
  final String? receiptName;
  final Uint8List? receiptBytes;
}

class _CloseCorrespondenceDialog extends StatefulWidget {
  const _CloseCorrespondenceDialog({required this.view});
  final DocumentView view;

  @override
  State<_CloseCorrespondenceDialog> createState() =>
      _CloseCorrespondenceDialogState();
}

class _CloseCorrespondenceDialogState
    extends State<_CloseCorrespondenceDialog> {
  final _outgoing = TextEditingController();
  final _track = TextEditingController();
  final _comment = TextEditingController();
  late DateTime _sent;
  String _method = 'email';
  String? _responseName;
  Uint8List? _responseBytes;
  String? _receiptName;
  Uint8List? _receiptBytes;
  String? _error;

  static const _methods = <String, String>{
    'email': 'Электронная почта',
    'post': 'Почта России (заказное)',
    'hand': 'Нарочно под подпись',
    'courier': 'Курьерская служба',
    'edo': 'ЭДО / СЭД',
    'other': 'Иной способ',
  };

  @override
  void initState() {
    super.initState();
    _sent = dateOnly(DateTime.now());
  }

  @override
  void dispose() {
    _outgoing.dispose();
    _track.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _pickResponse() async {
    final res = await pickAndReadFile(
      dialogTitle: 'Файл ответа (PDF или скан)',
    );
    if (res == null || !mounted) return;
    setState(() {
      _responseName = res.$1;
      _responseBytes = res.$2;
    });
  }

  Future<void> _pickReceipt() async {
    final res = await pickAndReadFile(
      dialogTitle: 'Подтверждение отправки (квитанция, опись)',
    );
    if (res == null || !mounted) return;
    setState(() {
      _receiptName = res.$1;
      _receiptBytes = res.$2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Закрыть ответом'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Укажите исходящие реквизиты ответа — документ будет отмечен исполненным, а сведения попадут в историю.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _outgoing,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Исходящий номер ответа *',
                  hintText: 'например, 05-14/1234',
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        final picked = await pickDateRu(
                          context,
                          initial: _sent,
                          helpText: 'Дата отправки ответа',
                        );
                        if (picked != null && mounted)
                          setState(() => _sent = picked);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Дата отправки',
                          prefixIcon: Icon(Icons.event_rounded, size: 18),
                        ),
                        child: Text(formatDate(_sent)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Способ отправки',
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _method,
                          isExpanded: true,
                          isDense: true,
                          items: _methods.entries
                              .map(
                                (e) => DropdownMenuItem(
                                  value: e.key,
                                  child: Text(
                                    e.value,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _method = v ?? 'email'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _track,
                decoration: const InputDecoration(
                  labelText: 'Трек-номер / номер квитанции',
                  prefixIcon: Icon(Icons.local_shipping_outlined, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _comment,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Комментарий'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _pickResponse,
                icon: const Icon(Icons.attach_file_rounded, size: 17),
                label: Text(
                  _responseName == null
                      ? 'Приложить файл ответа'
                      : 'Ответ: $_responseName',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _pickReceipt,
                icon: const Icon(Icons.receipt_long_outlined, size: 17),
                label: Text(
                  _receiptName == null
                      ? 'Приложить подтверждение отправки'
                      : 'Подтверждение: $_receiptName',
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: () {
            if (_outgoing.text.trim().isEmpty) {
              setState(() => _error = 'Укажите исходящий номер ответа.');
              return;
            }
            Navigator.of(context).pop(
              _CloseCorrespondenceInput(
                outgoingNumber: _outgoing.text.trim(),
                sentDate: _sent,
                method: _method,
                trackNumber: _track.text.trim(),
                comment: _comment.text.trim(),
                responseName: _responseName,
                responseBytes: _responseBytes,
                receiptName: _receiptName,
                receiptBytes: _receiptBytes,
              ),
            );
          },
          icon: const Icon(Icons.mark_email_read_outlined, size: 18),
          label: const Text('Закрыть ответом'),
        ),
      ],
    );
  }
}

class _RecurringDoneInput {
  const _RecurringDoneInput({
    required this.completedOn,
    required this.note,
    this.proofName,
    this.proofBytes,
  });
  final DateTime completedOn;
  final String note;
  final String? proofName;
  final Uint8List? proofBytes;
}

class _RecurringDoneDialog extends StatefulWidget {
  const _RecurringDoneDialog({required this.view});
  final DocumentView view;

  @override
  State<_RecurringDoneDialog> createState() => _RecurringDoneDialogState();
}

class _RecurringDoneDialogState extends State<_RecurringDoneDialog> {
  final _note = TextEditingController();
  late DateTime _completedOn;
  String? _proofName;
  Uint8List? _proofBytes;

  @override
  void initState() {
    super.initState();
    _completedOn = dateOnly(DateTime.now());
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickProof() async {
    final res = await pickAndReadFile(
      dialogTitle: 'Подтверждение выполнения за период',
    );
    if (res == null || !mounted) return;
    setState(() {
      _proofName = res.$1;
      _proofBytes = res.$2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final next = RecurrenceRule.parse(widget.view.doc.recurrenceRule)
        .nextOccurrence(
          msToDate(widget.view.doc.dueDate) ?? _completedOn,
          completedAt: _completedOn,
        );
    return AlertDialog(
      title: const Text('Выполнено в этом периоде'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              next == null
                  ? 'Следующий срок по правилу периодичности не задан — документ будет отмечен исполненным.'
                  : 'Период будет закрыт, а срок перенесён на следующую дату: ${formatDateLongRu(next)}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final picked = await pickDateRu(
                  context,
                  initial: _completedOn,
                  helpText: 'Дата фактического выполнения',
                );
                if (picked != null && mounted)
                  setState(() => _completedOn = picked);
              },
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Дата выполнения',
                  prefixIcon: Icon(Icons.event_available_rounded, size: 18),
                ),
                child: Text(formatDateLongRu(_completedOn)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Комментарий к выполнению',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pickProof,
              icon: const Icon(Icons.attach_file_rounded, size: 17),
              label: Text(
                _proofName == null
                    ? 'Приложить доказательство (необязательно)'
                    : 'Доказательство: $_proofName',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).pop(
            _RecurringDoneInput(
              completedOn: _completedOn,
              note: _note.text.trim(),
              proofName: _proofName,
              proofBytes: _proofBytes,
            ),
          ),
          icon: const Icon(Icons.event_repeat_rounded, size: 18),
          label: const Text('Закрыть период'),
        ),
      ],
    );
  }
}

class _ReminderSnoozeResult {
  const _ReminderSnoozeResult.until(DateTime this.until) : clear = false;
  const _ReminderSnoozeResult.clear() : until = null, clear = true;

  final DateTime? until;
  final bool clear;
}

class _ReminderSnoozeDialog extends StatelessWidget {
  const _ReminderSnoozeDialog({this.currentUntil});

  final DateTime? currentUntil;

  Future<void> _pickDate(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: currentUntil != null && currentUntil!.isAfter(now)
          ? currentUntil!
          : now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Отложить напоминание до даты',
    );
    if (picked == null || !context.mounted) return;
    var until = DateTime(picked.year, picked.month, picked.day, 9, 0);
    if (!until.isAfter(DateTime.now())) {
      until = DateTime.now().add(const Duration(hours: 1));
    }
    Navigator.of(context).pop(_ReminderSnoozeResult.until(until));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final tomorrowAtNine = DateTime(
      now.year,
      now.month,
      now.day,
      9,
    ).add(const Duration(days: 1));
    final presets = <(String, DateTime)>[
      ('Через 1 час', now.add(const Duration(hours: 1))),
      ('Через 3 часа', now.add(const Duration(hours: 3))),
      ('Завтра в 9:00', tomorrowAtNine),
      ('Через 3 дня', now.add(const Duration(days: 3))),
      ('Через 7 дней', now.add(const Duration(days: 7))),
    ];
    return AlertDialog(
      title: const Text('Отложить напоминание'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (currentUntil != null) ...[
                Text(
                  'Напоминания отложены до ${formatDateTime(currentUntil!)}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                'Срок документа при этом не меняется — уведомления по нему не будут приходить до выбранного времени.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final preset in presets)
                    ActionChip(
                      label: Text(preset.$1),
                      onPressed: () =>
                          Navigator.of(context)
                              .pop(_ReminderSnoozeResult.until(preset.$2)),
                    ),
                  OutlinedButton(
                    onPressed: () => _pickDate(context),
                    child: const Text('Выбрать дату…'),
                  ),
                ],
              ),
              if (currentUntil != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () =>
                      Navigator.of(context)
                          .pop(const _ReminderSnoozeResult.clear()),
                  icon: const Icon(
                    Icons.notifications_active_outlined,
                    size: 18,
                  ),
                  label: const Text('Возобновить напоминания'),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
      ],
    );
  }
}

class _OcrDiffDialog extends StatelessWidget {
  const _OcrDiffDialog({required this.oldText, required this.newText});
  final String oldText;
  final String newText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final segments = OcrDiff.diff(oldText, newText);
    final similarity = (OcrDiff.similarity(oldText, newText) * 100).round();
    final spans = <InlineSpan>[];
    for (final seg in segments) {
      final color = switch (seg.kind) {
        OcrDiffKind.added => const Color(0xFF16A34A),
        OcrDiffKind.removed => const Color(0xFFDC2626),
        OcrDiffKind.unchanged => theme.colorScheme.onSurface,
      };
      spans.add(
        TextSpan(
          text: seg.text,
          style: TextStyle(
            color: color,
            backgroundColor: switch (seg.kind) {
              OcrDiffKind.added => const Color(
                0xFF16A34A,
              ).withValues(alpha: 0.16),
              OcrDiffKind.removed => const Color(
                0xFFDC2626,
              ).withValues(alpha: 0.14),
              OcrDiffKind.unchanged => null,
            },
            decoration: seg.kind == OcrDiffKind.removed
                ? TextDecoration.lineThrough
                : null,
            fontFamily: 'DocRadarMono',
            fontSize: 12.5,
            height: 1.45,
          ),
        ),
      );
    }
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.compare_arrows_rounded, size: 22),
          const SizedBox(width: 8),
          const Expanded(child: Text('Сравнение OCR с прошлой версией')),
          Text('$similarity%', style: theme.textTheme.titleSmall),
        ],
      ),
      content: SizedBox(
        width: 760,
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _legend(theme, const Color(0xFF16A34A), 'Добавлено'),
                _legend(theme, const Color(0xFFDC2626), 'Удалено'),
                _legend(theme, theme.colorScheme.onSurface, 'Без изменений'),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: SingleChildScrollView(
                  child: oldText.trim().isEmpty && newText.trim().isEmpty
                      ? const Text('В обеих версиях пока нет OCR-текста.')
                      : SelectableText.rich(TextSpan(children: spans)),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              oldText.trim().isEmpty
                  ? 'У прошлой версии нет OCR-текста — показаны только добавления.'
                  : newText.trim().isEmpty
                  ? 'У текущей версии пока нет OCR-текста — показаны только удаления.'
                  : 'Сравнение выполняется локально по сохранённому OCR-тексту вложений.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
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

  Widget _legend(ThemeData theme, Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(width: 5),
      Text(label, style: theme.textTheme.labelSmall),
    ],
  );
}
