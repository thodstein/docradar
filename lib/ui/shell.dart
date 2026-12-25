import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;

import '../app/scope.dart';
import '../features/archive/presentation/widgets/bulk_import_dialog.dart';
import '../features/archive/presentation/widgets/bundle_tray_bar.dart';
import '../features/inspection/inspection_mode_screen.dart';
import 'widgets/command_palette.dart';
import 'widgets/common.dart';
import 'widgets/new_document_dialog.dart';
import 'widgets/pickers.dart';

class _NavItem {
  const _NavItem(this.path, this.label, this.icon, {this.selectedIcon});
  final String path;
  final String label;
  final IconData icon;
  final IconData? selectedIcon;
}

const _items = <_NavItem>[
  _NavItem(
    '/',
    'Обзор',
    Icons.space_dashboard_outlined,
    selectedIcon: Icons.space_dashboard_rounded,
  ),
  _NavItem(
    '/registry',
    'Реестр',
    Icons.inventory_2_outlined,
    selectedIcon: Icons.inventory_2_rounded,
  ),
  _NavItem(
    '/archive',
    'Архив',
    Icons.folder_special_outlined,
    selectedIcon: Icons.folder_special_rounded,
  ),
  _NavItem(
    '/inbox',
    'Входящие',
    Icons.inbox_outlined,
    selectedIcon: Icons.inbox_rounded,
  ),
  _NavItem(
    '/dossiers',
    'Досье',
    Icons.rule_folder_outlined,
    selectedIcon: Icons.rule_folder_rounded,
  ),
  _NavItem(
    '/reports',
    'Отчёты',
    Icons.insert_chart_outlined_rounded,
    selectedIcon: Icons.insert_chart_rounded,
  ),
  _NavItem(
    '/matrix',
    'Матрица',
    Icons.grid_on_outlined,
    selectedIcon: Icons.grid_on_rounded,
  ),
  _NavItem('/audit', 'Журнал', Icons.history_rounded),
  _NavItem('/sync', 'Синхронизация', Icons.sync_rounded),
  _NavItem('/trash', 'Корзина', Icons.delete_outline_rounded),
  _NavItem(
    '/releases',
    'Релизы',
    Icons.new_releases_outlined,
    selectedIcon: Icons.new_releases_rounded,
  ),
  _NavItem(
    '/settings',
    'Настройки',
    Icons.settings_outlined,
    selectedIcon: Icons.settings_rounded,
  ),
];

const _inboxIndex = 3;

int _selectedIndex(String location) {
  if (location == '/' || location.isEmpty) return 0;
  // Web-access settings live under Settings in the navigation hierarchy.
  if (location == '/web-access' || location.startsWith('/web-access/')) {
    return _items.indexWhere((item) => item.path == '/settings');
  }
  for (var i = _items.length - 1; i >= 0; i--) {
    final path = _items[i].path;
    if (path != '/' &&
        (location == path ||
            location.startsWith('$path/') ||
            location.startsWith('$path?')))
      return i;
  }
  if (location.startsWith('/doc/')) return 1;
  return 0;
}

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.child, required this.location});

  final Widget child;
  final String location;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    if (controller.inspectionMode) return const InspectionModeScreen();
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final index = _selectedIndex(location);
    final inboxCount = controller.inboxViews.length;
    final urgent = controller.notificationPlan?.overdue ?? 0;

    void go(int i) {
      final target = _items[i].path;
      if (target == location) return;
      context.go(target);
    }

    final busy = BusyStrip(
      busy: controller.busy,
      label: controller.busyLabel,
      progress: controller.progress,
    );

    if (width >= 940) {
      final extended = width >= 1320;
      return _withShortcuts(
        context,
        Scaffold(
          body: Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  border: Border(
                    right: BorderSide(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.7,
                      ),
                    ),
                  ),
                ),
                child: NavigationRail(
                  extended: extended,
                  scrollable: true,
                  selectedIndex: index,
                  onDestinationSelected: go,
                  minWidth: 76,
                  minExtendedWidth: 228,
                  labelType: extended
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  groupAlignment: -0.86,
                  leading: Padding(
                    padding: EdgeInsets.fromLTRB(
                      extended ? 20 : 12,
                      12,
                      extended ? 20 : 12,
                      10,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Brand(extended: extended),
                        const SizedBox(height: 8),
                        if (extended)
                          SizedBox(
                            width: 188,
                            child: Tooltip(
                              message: 'Поиск и команды (Ctrl+K)',
                              child: OutlinedButton.icon(
                                onPressed: () => showCommandPalette(context),
                                icon: const Icon(
                                  Icons.search_rounded,
                                  size: 17,
                                ),
                                label: const Text(
                                  'Поиск и команды',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          IconButton(
                            tooltip: 'Поиск и команды (Ctrl+K)',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => showCommandPalette(context),
                            icon: const Icon(Icons.search_rounded),
                          ),
                      ],
                    ),
                  ),
                  destinations: [
                    for (var i = 0; i < _items.length; i++)
                      NavigationRailDestination(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        icon: _badged(
                          _items[i].icon,
                          badge: i == _inboxIndex && inboxCount > 0
                              ? '$inboxCount'
                              : (i == 0 && urgent > 0 ? '$urgent' : null),
                          color: i == 0 && urgent > 0
                              ? theme.colorScheme.error
                              : theme.colorScheme.primary,
                        ),
                        selectedIcon: _badged(
                          _items[i].selectedIcon ?? _items[i].icon,
                          badge: i == _inboxIndex && inboxCount > 0
                              ? '$inboxCount'
                              : (i == 0 && urgent > 0 ? '$urgent' : null),
                          color: i == 0 && urgent > 0
                              ? theme.colorScheme.error
                              : theme.colorScheme.primary,
                        ),
                        label: Text(_items[i].label),
                      ),
                  ],
                  trailing: SizedBox(
                    width: extended ? 204 : 56,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          extended ? 12 : 6,
                          0,
                          extended ? 12 : 6,
                          16,
                        ),
                        child: extended
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!kIsWeb &&
                                      (Platform.isWindows ||
                                          Platform.isLinux ||
                                          Platform.isMacOS)) ...[
                                    SizedBox(
                                      width: double.infinity,
                                      child: ActionChip(
                                        avatar: Icon(
                                          controller.webAccessActive
                                              ? (controller
                                                            .webAccessPublicUrl !=
                                                        null
                                                    ? Icons.public_rounded
                                                    : Icons.sync_rounded)
                                              : Icons.cloud_outlined,
                                          size: 16,
                                          color: controller.webAccessActive
                                              ? (controller
                                                            .webAccessPublicUrl !=
                                                        null
                                                    ? const Color(0xFF16A34A)
                                                    : const Color(0xFFD97706))
                                              : null,
                                        ),
                                        label: Text(
                                          controller.webAccessActive
                                              ? (controller
                                                            .webAccessPublicUrl !=
                                                        null
                                                    ? 'Веб-сервер активен'
                                                    : 'Сервер · переподкл.')
                                              : 'Запустить веб-сервер',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        onPressed: () {
                                          if (controller.webAccessActive) {
                                            context.go('/web-access');
                                          } else {
                                            unawaited(
                                              controller.startWebAccess(),
                                            );
                                          }
                                        },
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                  ],
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: controller.panicLock,
                                          icon: const Icon(
                                            Icons.lock_rounded,
                                            size: 17,
                                          ),
                                          label: const Text(
                                            'Заблокировать',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 40),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      IconButton(
                                        tooltip: 'Паника (Ctrl+Shift+L)',
                                        onPressed: controller.panicLock,
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          Icons.visibility_off_outlined,
                                          color: theme.colorScheme.error,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!kIsWeb &&
                                      (Platform.isWindows ||
                                          Platform.isLinux ||
                                          Platform.isMacOS))
                                    IconButton(
                                      tooltip: controller.webAccessActive
                                          ? (controller.webAccessPublicUrl !=
                                                    null
                                                ? 'Веб-сервер активен'
                                                : 'Сервер · переподключение…')
                                          : 'Запустить веб-сервер',
                                      onPressed: () {
                                        if (controller.webAccessActive) {
                                          context.go('/web-access');
                                        } else {
                                          unawaited(
                                            controller.startWebAccess(),
                                          );
                                        }
                                      },
                                      icon: Icon(
                                        controller.webAccessActive
                                            ? (controller.webAccessPublicUrl !=
                                                      null
                                                  ? Icons.public_rounded
                                                  : Icons.sync_rounded)
                                            : Icons.cloud_outlined,
                                        color: controller.webAccessActive
                                            ? (controller.webAccessPublicUrl !=
                                                      null
                                                  ? const Color(0xFF16A34A)
                                                  : const Color(0xFFD97706))
                                            : null,
                                      ),
                                    ),
                                  IconButton(
                                    tooltip: 'Заблокировать',
                                    onPressed: controller.panicLock,
                                    icon: const Icon(Icons.lock_rounded),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    busy,
                    Expanded(child: child),
                    const BundleTrayBar(),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Mobile / narrow layout
    const mobileTabs = [0, 1, 2, 3, 4];
    final tabIndex = mobileTabs.contains(index) ? mobileTabs.indexOf(index) : 0;
    return _withShortcuts(
      context,
      Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          title: Row(children: [Expanded(child: _Brand(extended: true))]),
          actions: [
            IconButton(
              tooltip: 'Поиск и команды (Ctrl+K)',
              onPressed: () => showCommandPalette(context),
              icon: const Icon(Icons.search_rounded),
            ),
            IconButton(
              tooltip: 'Синхронизация',
              onPressed: () => context.go('/sync'),
              icon: const Icon(Icons.sync_rounded),
            ),
            PopupMenuButton<String>(
              tooltip: 'Ещё',
              onSelected: (v) {
                if (v == 'lock') {
                  controller.panicLock();
                } else {
                  context.go(v);
                }
              },
              itemBuilder: (ctx) => const [
                PopupMenuItem(
                  value: '/reports',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.insert_chart_outlined_rounded),
                    title: Text('Отчёты'),
                  ),
                ),
                PopupMenuItem(
                  value: '/matrix',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.grid_on_outlined),
                    title: Text('Матрица контроля'),
                  ),
                ),
                PopupMenuItem(
                  value: '/scan',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.document_scanner_outlined),
                    title: Text('Сканер документов'),
                  ),
                ),
                PopupMenuItem(
                  value: '/calculator',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.calculate_outlined),
                    title: Text('Калькулятор сроков'),
                  ),
                ),
                PopupMenuItem(
                  value: '/templates',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.bookmarks_outlined),
                    title: Text('Шаблоны карточек'),
                  ),
                ),
                PopupMenuItem(
                  value: '/tags',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.sell_outlined),
                    title: Text('Теги и метки'),
                  ),
                ),
                PopupMenuItem(
                  value: '/duplicates',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.file_copy_outlined),
                    title: Text('Дубликаты'),
                  ),
                ),
                PopupMenuItem(
                  value: '/archive',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.folder_special_outlined),
                    title: Text('Архив документов'),
                  ),
                ),
                PopupMenuItem(
                  value: '/archive/routing',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.rule_folder_outlined),
                    title: Text('Правила автосортировки'),
                  ),
                ),
                PopupMenuItem(
                  value: '/audit',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.history_rounded),
                    title: Text('Журнал действий'),
                  ),
                ),
                PopupMenuItem(
                  value: '/trash',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.delete_outline_rounded),
                    title: Text('Корзина'),
                  ),
                ),
                PopupMenuItem(
                  value: '/releases',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.new_releases_outlined),
                    title: Text('Релизы GitHub'),
                  ),
                ),
                PopupMenuItem(
                  value: '/settings',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.settings_outlined),
                    title: Text('Настройки'),
                  ),
                ),
                PopupMenuItem(
                  value: '/help',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.help_outline_rounded),
                    title: Text('Справка и OCR'),
                  ),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: 'lock',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.lock_rounded),
                    title: Text('Заблокировать'),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: Column(
          children: [
            busy,
            Expanded(child: child),
            const BundleTrayBar(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tabIndex,
          onDestinationSelected: (i) {
            go(mobileTabs[i]);
          },
          destinations: [
            for (final i in mobileTabs)
              NavigationDestination(
                icon: _badged(
                  _items[i].icon,
                  badge: i == _inboxIndex && inboxCount > 0
                      ? '$inboxCount'
                      : (i == 0 && urgent > 0 ? '$urgent' : null),
                  color: i == 0 && urgent > 0
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
                selectedIcon: _badged(
                  _items[i].selectedIcon ?? _items[i].icon,
                  badge: i == _inboxIndex && inboxCount > 0
                      ? '$inboxCount'
                      : (i == 0 && urgent > 0 ? '$urgent' : null),
                  color: i == 0 && urgent > 0
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
                label: _items[i].label,
              ),
          ],
        ),
      ),
    );
  }

  Widget _withShortcuts(BuildContext context, Widget child) =>
      _ShellEnhancements(
        onPaste: () => _pasteIntoInbox(context),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
                showCommandPalette(context),
            const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
                unawaited(_openNewDocument(context)),
            const SingleActivator(LogicalKeyboardKey.keyL, control: true): () =>
                unawaited(AppScope.read(context).lock()),
            const SingleActivator(
              LogicalKeyboardKey.keyL,
              control: true,
              shift: true,
            ): () =>
                unawaited(AppScope.read(context).panicLock()),
            const SingleActivator(
              LogicalKeyboardKey.comma,
              control: true,
            ): () =>
                context.go('/settings'),
            const SingleActivator(LogicalKeyboardKey.f1): () =>
                context.go('/help'),
          },
          child: child,
        ),
      );

  Widget _badged(IconData icon, {String? badge, Color? color}) {
    if (badge == null) return Icon(icon);
    final n = int.tryParse(badge);
    final label = n != null && n > 99 ? '99+' : badge;
    return Badge(label: Text(label), backgroundColor: color, child: Icon(icon));
  }
}

Future<void> _openNewDocument(BuildContext context) async {
  final view = await showNewDocumentDialog(context);
  if (view != null && context.mounted) {
    showSnack(context, 'Документ «${view.title}» создан.');
    context.go('/doc/${view.id}');
  }
}

/// `Ctrl+V`: pastes files (Explorer) or a screenshot/image from the system
/// clipboard straight into the encrypted Inbox (spec §6.1).
Future<void> _pasteIntoInbox(BuildContext context) async {
  final controller = AppScope.read(context);
  if (!controller.isUnlocked || controller.importing) return;
  try {
    final paths = await Pasteboard.files();
    final files = paths
        .where((path) => path.isNotEmpty && File(path).existsSync())
        .map(File.new)
        .toList();
    if (files.isNotEmpty) {
      final res = await controller.importFiles(files, toInbox: true);
      if (context.mounted) {
        final ok = res
            .where((r) => r.status == 'imported' || r.status == 'duplicate')
            .length;
        final cancelled = res.where((r) => r.status == 'cancelled').length;
        showSnack(
          context,
          cancelled > 0
              ? 'Вставлено из буфера: $ok → Входящие · отменено: $cancelled'
              : 'Вставлено из буфера: $ok → Входящие',
        );
      }
      return;
    }
    final bytes = await Pasteboard.image;
    if (bytes == null || bytes.isEmpty) return;
    final tmpDir = Directory(p.join(controller.vaultDir.path, 'tmp'));
    if (!tmpDir.existsSync()) tmpDir.createSync(recursive: true);
    final file = File(
      p.join(tmpDir.path, 'paste_${DateTime.now().millisecondsSinceEpoch}.png'),
    );
    try {
      await file.writeAsBytes(bytes, flush: true);
      await controller.importFiles([file], toInbox: true);
      if (context.mounted)
        showSnack(
          context,
          'Изображение из буфера обмена добавлено во «Входящие».',
        );
    } finally {
      try {
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
    }
  } catch (_) {
    if (context.mounted)
      showSnack(
        context,
        'Не удалось вставить данные из буфера обмена.',
        error: true,
      );
  }
}

/// Wraps the shell with window-wide drag & drop (files dropped anywhere are
/// imported into the Inbox) and the `Ctrl+V` paste shortcut. Text fields keep
/// their native paste because the handler ignores the key while an
/// [EditableText] has focus.
class _ShellEnhancements extends StatefulWidget {
  const _ShellEnhancements({required this.onPaste, required this.child});
  final Future<void> Function() onPaste;
  final Widget child;

  @override
  State<_ShellEnhancements> createState() => _ShellEnhancementsState();
}

class _ShellEnhancementsState extends State<_ShellEnhancements> {
  bool _dragging = false;
  bool _desktop = false;

  @override
  void initState() {
    super.initState();
    try {
      _desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    } catch (_) {
      _desktop = false;
    }
  }

  Future<void> _onDrop(DropDoneDetails details) async {
    setState(() => _dragging = false);
    final controller = AppScope.read(context);
    if (!controller.isUnlocked || controller.importing) return;
    final files = <File>[];
    final dirs = <String>[];
    final temp = <File>[];
    Future<void> collect(DropItem item) async {
      final path = item.path;
      // On Windows desktop_drop delivers directories as DropItemFile with the
      // folder path (no DropItemDirectory); detect the directory first.
      if (path.isNotEmpty && Directory(path).existsSync()) {
        dirs.add(path);
        return;
      }
      if (item is DropItemDirectory) {
        for (final child in item.children) {
          await collect(child);
        }
        return;
      }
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
      if (!mounted) return;
      if (dirs.isNotEmpty) {
        // Dragging a folder opens the bulk-import wizard seeded with that
        // folder (preview count/structure, preserve tree, OCR, AutoRouter).
        await showBulkImportDialog(context, initialPath: dirs.first);
        if (dirs.length > 1 && mounted) {
          showSnack(
            context,
            'Открыт импорт первой папки; остальные папки перетащите по очереди.',
          );
        }
      }
      if (files.isEmpty) return;
      final res = await controller.importFiles(files, toInbox: true);
      if (mounted) {
        final ok = res
            .where((r) => r.status == 'imported' || r.status == 'duplicate')
            .length;
        final cancelled = res.where((r) => r.status == 'cancelled').length;
        showSnack(
          context,
          cancelled > 0
              ? 'Перетащено во «Входящие»: $ok · отменено: $cancelled'
              : 'Перетащено во «Входящие»: $ok',
        );
      }
    } finally {
      for (final t in temp) {
        try {
          if (t.existsSync()) t.deleteSync();
        } catch (_) {}
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Focus(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.keyV &&
            HardwareKeyboard.instance.isControlPressed) {
          final focused = FocusManager.instance.primaryFocus?.context;
          if (focused != null &&
              (focused.widget is EditableText ||
                  focused.findAncestorWidgetOfExactType<EditableText>() !=
                      null)) {
            return KeyEventResult.ignored;
          }
          widget.onPaste();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Stack(
        children: [
          widget.child,
          if (_dragging)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: theme.colorScheme.primary.withValues(alpha: 0.10),
                  alignment: Alignment.center,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: theme.colorScheme.primary,
                        width: 2,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.download_rounded,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        const Flexible(
                          child: Text(
                            'Отпустите файлы — во «Входящие», папку — в мастер импорта Архива',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (!_desktop) return content;
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: _onDrop,
      child: content,
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.extended});
  final bool extended;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mark = Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primary,
            Color.lerp(
              theme.colorScheme.primary,
              const Color(0xFF0A2E33),
              0.45,
            )!,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(11),
      ),
      child: const Icon(Icons.radar_rounded, color: Colors.white, size: 22),
    );
    if (!extended) return mark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'DocRadar',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  height: 1.05,
                ),
              ),
              Text(
                'локальный контур',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
