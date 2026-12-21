import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../app/scope.dart';
import 'widgets/common.dart';

class _NavItem {
  const _NavItem(this.path, this.label, this.icon, {this.selectedIcon});
  final String path;
  final String label;
  final IconData icon;
  final IconData? selectedIcon;
}

const _items = <_NavItem>[
  _NavItem('/', 'Обзор', Icons.space_dashboard_outlined, selectedIcon: Icons.space_dashboard_rounded),
  _NavItem('/registry', 'Реестр', Icons.inventory_2_outlined, selectedIcon: Icons.inventory_2_rounded),
  _NavItem('/inbox', 'Входящие', Icons.inbox_outlined, selectedIcon: Icons.inbox_rounded),
  _NavItem('/dossiers', 'Досье', Icons.rule_folder_outlined, selectedIcon: Icons.rule_folder_rounded),
  _NavItem('/reports', 'Отчёты', Icons.insert_chart_outlined_rounded, selectedIcon: Icons.insert_chart_rounded),
  _NavItem('/sync', 'Синхронизация', Icons.sync_rounded),
  _NavItem('/trash', 'Корзина', Icons.delete_outline_rounded),
  _NavItem('/settings', 'Настройки', Icons.settings_outlined, selectedIcon: Icons.settings_rounded),
];

int _selectedIndex(String location) {
  if (location == '/' || location.isEmpty) return 0;
  for (var i = _items.length - 1; i >= 0; i--) {
    final path = _items[i].path;
    if (path != '/' && (location == path || location.startsWith('$path/') || location.startsWith('$path?'))) return i;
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

    final busy = BusyStrip(busy: controller.busy, label: controller.busyLabel, progress: controller.progress);

    if (width >= 940) {
      final extended = width >= 1320;
      return Scaffold(
        body: Row(
          children: [
            Container(
              decoration: BoxDecoration(border: Border(right: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7)))),
              child: NavigationRail(
                extended: extended,
                selectedIndex: index,
                onDestinationSelected: go,
                minWidth: 76,
                minExtendedWidth: 228,
                labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                groupAlignment: -0.86,
                leading: Padding(
                  padding: EdgeInsets.fromLTRB(extended ? 20 : 12, 18, extended ? 20 : 12, 14),
                  child: _Brand(extended: extended),
                ),
                destinations: [
                  for (var i = 0; i < _items.length; i++)
                    NavigationRailDestination(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      icon: _badged(_items[i].icon, badge: i == 2 && inboxCount > 0 ? '$inboxCount' : (i == 0 && urgent > 0 ? '$urgent' : null), color: i == 0 && urgent > 0 ? theme.colorScheme.error : theme.colorScheme.primary),
                      selectedIcon: _badged(_items[i].selectedIcon ?? _items[i].icon, badge: i == 2 && inboxCount > 0 ? '$inboxCount' : (i == 0 && urgent > 0 ? '$urgent' : null), color: i == 0 && urgent > 0 ? theme.colorScheme.error : theme.colorScheme.primary),
                      label: Text(_items[i].label),
                    ),
                ],
                trailing: SizedBox(
                  width: extended ? 204 : 56,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(extended ? 12 : 6, 0, extended ? 12 : 6, 16),
                      child: extended
                          ? Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: controller.panicLock,
                                    icon: const Icon(Icons.lock_rounded, size: 17),
                                    label: const Text('Заблокировать', maxLines: 1, overflow: TextOverflow.ellipsis),
                                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 10)),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: 'Паника (Ctrl+Shift+L)',
                                  onPressed: controller.panicLock,
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(Icons.visibility_off_outlined, color: theme.colorScheme.error),
                                ),
                              ],
                            )
                          : IconButton(
                              tooltip: 'Заблокировать',
                              onPressed: controller.panicLock,
                              icon: const Icon(Icons.lock_rounded),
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
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Mobile / narrow layout
    const mobileTabs = [0, 1, 2, 3, 4];
    final tabIndex = mobileTabs.contains(index) ? mobileTabs.indexOf(index) : 0;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(children: [_Brand(extended: true), const Spacer()]),
        actions: [
          IconButton(tooltip: 'Синхронизация', onPressed: () => context.go('/sync'), icon: const Icon(Icons.sync_rounded)),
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
              PopupMenuItem(value: '/reports', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.insert_chart_outlined_rounded), title: Text('Отчёты'))),
              PopupMenuItem(value: '/trash', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.delete_outline_rounded), title: Text('Корзина'))),
              PopupMenuItem(value: '/settings', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.settings_outlined), title: Text('Настройки'))),
              PopupMenuDivider(),
              PopupMenuItem(value: 'lock', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.lock_rounded), title: Text('Заблокировать'))),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [busy, Expanded(child: child)]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tabIndex,
        onDestinationSelected: (i) {
          if (tabIndex == i && mobileTabs.contains(index)) return;
          go(mobileTabs[i]);
        },
        destinations: [
          for (final i in mobileTabs)
            NavigationDestination(
              icon: _badged(_items[i].icon, badge: i == 2 && inboxCount > 0 ? '$inboxCount' : (i == 0 && urgent > 0 ? '$urgent' : null), color: i == 0 && urgent > 0 ? theme.colorScheme.error : theme.colorScheme.primary),
              selectedIcon: _badged(_items[i].selectedIcon ?? _items[i].icon, badge: i == 2 && inboxCount > 0 ? '$inboxCount' : (i == 0 && urgent > 0 ? '$urgent' : null), color: i == 0 && urgent > 0 ? theme.colorScheme.error : theme.colorScheme.primary),
              label: _items[i].label,
            ),
        ],
      ),
    );
  }

  Widget _badged(IconData icon, {String? badge, Color? color}) {
    if (badge == null) return Icon(icon);
    return Badge(label: Text(badge), backgroundColor: color, child: Icon(icon));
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
        gradient: LinearGradient(colors: [theme.colorScheme.primary, Color.lerp(theme.colorScheme.primary, const Color(0xFF0A2E33), 0.45)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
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
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('DocRadar', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.2, height: 1.05)),
            Text('локальный контур', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, letterSpacing: 0.1)),
          ],
        ),
      ],
    );
  }
}
