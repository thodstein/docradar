import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../data/models.dart';
import '../screens/inbox_screen.dart';
import '../../services/update_service.dart';
import 'common.dart';
import 'ai_vault_qa_dialog.dart';
import 'document_files.dart';
import 'new_document_dialog.dart';

/// Command palette (`Ctrl+K`): full-text search with operators plus quick
/// navigation and app commands.
Future<void> showCommandPalette(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (ctx) => _CommandPaletteDialog(hostContext: context),
  );
}

class _CommandPaletteDialog extends StatefulWidget {
  const _CommandPaletteDialog({required this.hostContext});
  final BuildContext hostContext;

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _selectedKey = GlobalKey();
  Timer? _debounce;
  List<DocumentView> _results = const [];
  bool _searching = false;
  int _selected = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _moveSelection(int next, int total) {
    setState(() => _selected = next % total);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _selectedKey.currentContext;
      if (!mounted || ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    });
  }

  void _insertOperator(String op) {
    _query.value = TextEditingValue(
      text: op,
      selection: TextSelection.collapsed(offset: op.length),
    );
    setState(() {});
    _focus.requestFocus();
    _onChanged(op);
  }

  Widget _operatorChip(String op) {
    final theme = Theme.of(context);
    return ActionChip(
      label: Text(op.trim(), style: theme.textTheme.labelSmall),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.zero,
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      onPressed: () => _insertOperator(op),
    );
  }

  List<_PaletteCommand> _commands() {
    final host = widget.hostContext;
    final controller = AppScope.read(host);
    return [
      _PaletteCommand(
        'Обзор',
        Icons.space_dashboard_outlined,
        () => host.go('/'),
      ),
      _PaletteCommand(
        'Реестр документов',
        Icons.inventory_2_outlined,
        () => host.go('/registry'),
      ),
      _PaletteCommand(
        'Архив документов',
        Icons.folder_special_outlined,
        () => host.go('/archive'),
      ),
      _PaletteCommand(
        'Автосортировка и правила',
        Icons.rule_rounded,
        () => host.go('/archive/routing'),
      ),
      _PaletteCommand(
        'Веб-доступ (удалённый вход)',
        Icons.public_rounded,
        () => host.go('/web-access'),
      ),
      _PaletteCommand(
        'Питание ПК, Telegram E2EE-мост и OmniCore',
        Icons.power_settings_new_rounded,
        () => host.go('/power'),
      ),
      _PaletteCommand(
        'Чат с ИИ по архиву (RAG)',
        Icons.psychology_outlined,
        () => showAiVaultQaDialog(
          host,
          heading: 'RAG-чат по архиву',
          contexts: const [],
        ),
      ),
      _PaletteCommand(
        'Заполнить готовый комплект (папки и примеры)',
        Icons.auto_fix_high_rounded,
        () async {
          final res = await controller.populateStarterWorkspace();
          if (res != null && host.mounted) {
            showSnack(host, res.summary);
          }
        },
      ),
      _PaletteCommand(
        'Входящие',
        Icons.inbox_outlined,
        () => host.go('/inbox'),
      ),
      _PaletteCommand(
        'Досье и комплектность',
        Icons.rule_folder_outlined,
        () => host.go('/dossiers'),
      ),
      _PaletteCommand(
        'Отчёты XLSX / PDF / ICS',
        Icons.insert_chart_outlined_rounded,
        () => host.go('/reports'),
      ),
      _PaletteCommand(
        'Матрица контроля',
        Icons.grid_on_rounded,
        () => host.go('/matrix'),
      ),
      _PaletteCommand(
        'Журнал действий',
        Icons.history_rounded,
        () => host.go('/audit'),
      ),
      _PaletteCommand(
        'Сканер документов',
        Icons.document_scanner_outlined,
        () => host.go('/scan'),
      ),
      _PaletteCommand(
        'Калькулятор сроков',
        Icons.calculate_outlined,
        () => host.go('/calculator'),
      ),
      _PaletteCommand(
        'Шаблоны карточек',
        Icons.bookmarks_outlined,
        () => host.go('/templates'),
      ),
      _PaletteCommand(
        'Теги и метки',
        Icons.sell_outlined,
        () => host.go('/tags'),
      ),
      _PaletteCommand(
        'Дубликаты',
        Icons.file_copy_outlined,
        () => host.go('/duplicates'),
      ),
      _PaletteCommand(
        'Справка и OCR',
        Icons.help_outline_rounded,
        () => host.go('/help'),
      ),
      _PaletteCommand(
        'Синхронизация',
        Icons.sync_rounded,
        () => host.go('/sync'),
      ),
      _PaletteCommand(
        'Корзина',
        Icons.delete_outline_rounded,
        () => host.go('/trash'),
      ),
      _PaletteCommand(
        'Релизы GitHub и автообновление',
        Icons.new_releases_outlined,
        () => host.go('/releases'),
      ),
      _PaletteCommand(
        'Настройки',
        Icons.settings_outlined,
        () => host.go('/settings'),
      ),
      _PaletteCommand('Новый документ', Icons.add_rounded, () {
        showNewDocumentDialog(host).then((v) {
          if (v != null) host.go('/doc/${v.id}');
        });
      }),
      _PaletteCommand(
        'Заблокировать хранилище',
        Icons.lock_rounded,
        controller.lock,
      ),
      _PaletteCommand(
        'Panic Lock (экстренно)',
        Icons.visibility_off_outlined,
        controller.panicLock,
      ),
      _PaletteCommand('Экспорт пакета…', Icons.folder_zip_outlined, () {
        _showBundlePicker(host);
      }),
      _PaletteCommand('Импорт Excel / CSV…', Icons.table_chart_outlined, () {
        showImportWizardDialog(host);
      }),
      _PaletteCommand(
        'Проверить обновления (папка / зеркало / GitHub)',
        Icons.system_update_rounded,
        () async {
          final res = await controller.checkForUpdates(silent: false);
          if (host.mounted) {
            showSnack(
              host,
              res.message,
              error:
                  res.status != UpdateCheckStatus.updateAvailable &&
                  res.status != UpdateCheckStatus.upToDate &&
                  res.status != UpdateCheckStatus.noManifest,
            );
          }
        },
      ),
      _PaletteCommand('Синхронизировать', Icons.sync_outlined, () async {
        final msg = await controller.syncAll();
        if (msg != null && host.mounted) {
          showSnack(
            host,
            msg,
            error: msg.contains('ошибками') || msg.contains('Нет сопряжённых'),
          );
        }
      }),
      _PaletteCommand('Создать резервную копию', Icons.backup_outlined, () {
        controller.createBackup();
      }),
      _PaletteCommand(
        'Синхронизировать папку',
        Icons.folder_shared_outlined,
        () {
          controller.syncWithFolder();
        },
      ),
      if (controller.pendingOcrAttachments.isNotEmpty)
        _PaletteCommand(
          'Распознать ожидающие OCR (${controller.pendingOcrAttachments.length})',
          Icons.playlist_play_rounded,
          () async {
            final summary = await controller.runPendingOcrQueue();
            if (host.mounted) {
              showSnack(
                host,
                summary.messageRu,
                error: summary.failed > 0 || summary.unavailable > 0,
              );
            }
          },
        ),
      _PaletteCommand(
        'Проверить резервные копии',
        Icons.verified_user_outlined,
        () async {
          final results = await controller.verifyLocalBackups();
          if (host.mounted) {
            final bad = results.where((r) => !r.ok).length;
            showSnack(
              host,
              results.isEmpty
                  ? 'Локальных резервных копий нет.'
                  : 'Проверено копий: ${results.length}, ошибок: $bad.',
              error: bad > 0,
            );
          }
        },
      ),
    ];
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () => _run(value));
  }

  Future<void> _run(String value) async {
    final q = value.trim();
    if (q.isEmpty) {
      if (mounted)
        setState(() {
          _results = const [];
          _searching = false;
          _selected = 0;
        });
      return;
    }
    if (mounted) setState(() => _searching = true);
    try {
      final r = await AppScope.read(context).runSearch(q, limit: 20);
      if (!mounted || _query.text.trim() != q) return;
      setState(() {
        _results = r;
        _searching = false;
        _selected = 0;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _results = const [];
          _searching = false;
        });
    }
  }

  void _close() {
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  void _activate(int index, {required List<_PaletteCommand> commands}) {
    final total = _results.length + commands.length;
    if (index < 0 || index >= total) return;
    if (index < _results.length) {
      final id = _results[index].id;
      _close();
      widget.hostContext.go('/doc/$id');
    } else {
      final cmd = commands[index - _results.length];
      _close();
      cmd.run();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final allCommands = _commands();
    final q = _query.text.trim().toLowerCase();
    final commands = q.isEmpty
        ? allCommands.take(6).toList()
        : allCommands.where((c) => c.label.toLowerCase().contains(q)).toList();
    final total = _results.length + commands.length;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 60),
      child: Focus(
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent) {
            if (event.logicalKey == LogicalKeyboardKey.arrowDown && total > 0) {
              _moveSelection(_selected + 1, total);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowUp && total > 0) {
              _moveSelection(_selected - 1 + total, total);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.escape) {
              _close();
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _query,
                        focusNode: _focus,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        decoration: const InputDecoration(
                          hintText: 'Поиск документов: текст OCR, status:overdue, owner:…, tag:…, due:<30d, noproof:',
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        onChanged: (v) {
                          setState(() {});
                          _onChanged(v);
                        },
                        onSubmitted: (_) =>
                            _activate(_selected, commands: commands),
                      ),
                    ),
                    if (_searching)
                      const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('Esc', style: theme.textTheme.labelSmall),
                    ),
                  ],
                ),
              ),
              if (_query.text.trim().isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _operatorChip('status:overdue'),
                        _operatorChip('due:<7d'),
                        _operatorChip('noproof: '),
                        _operatorChip('tag: '),
                      ],
                    ),
                  ),
                ),
              const Divider(height: 1),
              Flexible(
                child: total == 0
                    ? Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          _searching ? 'Поиск…' : 'Ничего не найдено. Попробуйте другой запрос или оператор фильтра.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView(
                        controller: _scroll,
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        children: [
                          if (_results.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                              child: Text(
                                'ДОКУМЕНТЫ · ${_results.length}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                          for (var i = 0; i < _results.length; i++)
                            _PaletteTile(
                              key: _selected == i ? _selectedKey : null,
                              selected: _selected == i,
                              icon: Icons.description_outlined,
                              color: _results[i].status.color,
                              title: _results[i].title,
                              subtitle:
                                  '${_results[i].docTypeRu}${(_results[i].doc.docNumber ?? '').isNotEmpty ? ' · № ${_results[i].doc.docNumber}' : ''} · ${_results[i].status.labelRu}',
                              onTap: () => _activate(i, commands: commands),
                              onHover: () => setState(() => _selected = i),
                            ),
                          if (commands.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                              child: Text(
                                'КОМАНДЫ · ${commands.length}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                          for (var i = 0; i < commands.length; i++)
                            _PaletteTile(
                              key: _selected == _results.length + i
                                  ? _selectedKey
                                  : null,
                              selected: _selected == _results.length + i,
                              icon: commands[i].icon,
                              color: theme.colorScheme.primary,
                              title: commands[i].label,
                              onTap: () => _activate(
                                _results.length + i,
                                commands: commands,
                              ),
                              onHover: () => setState(
                                () => _selected = _results.length + i,
                              ),
                            ),
                        ],
                      ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final narrow = constraints.maxWidth < 480;
                    return Row(
                      children: [
                        Expanded(
                          child: Text(
                            narrow ? '↑↓ · Enter' : '↑↓ выбрать · Enter открыть · Ctrl+K открыть палитру',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '100% локально',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showBundlePicker(BuildContext host) async {
  final controller = AppScope.read(host);
  final docs =
      controller.visibleViews.where((v) => v.doc.isDeleted == 0).toList()..sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
  if (docs.isEmpty) {
    showSnack(
      host,
      'В хранилище пока нет документов для экспорта.',
      error: true,
    );
    return;
  }
  final selected = await showDialog<List<DocumentView>>(
    context: host,
    builder: (_) => _BundlePickDialog(docs: docs),
  );
  if (selected == null || selected.isEmpty || !host.mounted) return;
  await showDialog<void>(
    context: host,
    barrierDismissible: false,
    builder: (_) => BundleExportDialog(docs: selected, redactions: const {}),
  );
}

class _BundlePickDialog extends StatefulWidget {
  const _BundlePickDialog({required this.docs});
  final List<DocumentView> docs;

  @override
  State<_BundlePickDialog> createState() => _BundlePickDialogState();
}

class _BundlePickDialogState extends State<_BundlePickDialog> {
  final _query = TextEditingController();
  final Set<String> _picked = {};

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = _query.text.trim().toLowerCase();
    final docs = q.isEmpty
        ? widget.docs
        : widget.docs
              .where(
                (v) =>
                    v.title.toLowerCase().contains(q) ||
                    (v.doc.docNumber ?? '').toLowerCase().contains(q) ||
                    (v.doc.ownerName ?? '').toLowerCase().contains(q),
              )
              .toList();
    return AlertDialog(
      title: const Text('Экспорт пакета: выберите документы'),
      content: SizedBox(
        width: 560,
        height: 460,
        child: Column(
          children: [
            TextField(
              controller: _query,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded, size: 19),
                hintText: 'Название, номер или владелец…',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(
                  onPressed: () =>
                      setState(() => _picked.addAll(docs.map((d) => d.id))),
                  child: const Text('Выбрать все'),
                ),
                TextButton(
                  onPressed: () => setState(() => _picked.clear()),
                  child: const Text('Снять выбор'),
                ),
                const Spacer(),
                Text(
                  'Выбрано: ${_picked.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: docs.isEmpty
                  ? const Center(child: Text('Ничего не найдено'))
                  : ListView.builder(
                      itemCount: docs.length,
                      itemBuilder: (_, i) {
                        final v = docs[i];
                        return CheckboxListTile(
                          dense: true,
                          value: _picked.contains(v.id),
                          onChanged: (on) => setState(() {
                            if (on == true) {
                              _picked.add(v.id);
                            } else {
                              _picked.remove(v.id);
                            }
                          }),
                          secondary: Icon(
                            Icons.description_outlined,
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      },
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
          onPressed: _picked.isEmpty
              ? null
              : () {
                  final chosen = widget.docs
                      .where((d) => _picked.contains(d.id))
                      .toList();
                  Navigator.of(context).pop(chosen);
                },
          icon: const Icon(Icons.folder_zip_outlined, size: 18),
          label: Text('К мастеру экспорта (${_picked.length})'),
        ),
      ],
    );
  }
}

class _PaletteCommand {
  const _PaletteCommand(this.label, this.icon, this.run);
  final String label;
  final IconData icon;
  final VoidCallback run;
}

class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    super.key,
    required this.selected,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    required this.onTap,
    required this.onHover,
  });

  final bool selected;
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final VoidCallback onHover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      onHover: (_) => onHover(),
      child: InkWell(
        onTap: onTap,
        child: Container(
          color: selected
              ? theme.colorScheme.primary.withValues(alpha: 0.1)
              : null,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (selected) const Icon(Icons.keyboard_return_rounded, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}
