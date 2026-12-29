import 'package:go_router/go_router.dart';

import '../ui/screens/audit_screen.dart';
import '../ui/screens/control_matrix_screen.dart';
import '../ui/screens/dashboard_screen.dart';
import '../ui/screens/deadline_calculator_screen.dart';
import '../ui/screens/document_screen.dart';
import '../ui/screens/dossiers_screen.dart';
import '../ui/screens/duplicates_screen.dart';
import '../ui/screens/help_screen.dart';
import '../ui/screens/inbox_screen.dart';
import '../ui/screens/power_schedule_screen.dart';
import '../ui/screens/registry_screen.dart';
import '../ui/screens/releases_screen.dart';
import '../ui/screens/reports_screen.dart';
import '../ui/screens/scanner_screen.dart';
import '../ui/screens/settings_screen.dart';
import '../ui/screens/sync_screen.dart';
import '../ui/screens/tags_screen.dart';
import '../ui/screens/templates_screen.dart';
import '../ui/screens/trash_screen.dart';
import '../ui/shell.dart';
import '../features/archive/presentation/archive_shell_screen.dart';
import '../features/archive/presentation/routing_rules_screen.dart';
import '../features/remote_access/presentation/web_access_settings_screen.dart';
import 'app_controller.dart';

GoRouter createAppRouter(
  AppController controller, {
  String initialLocation = '/',
}) {
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: controller,
    redirect: (context, state) {
      // Inspection / kiosk mode blocks navigation to settings, search,
      // registry and any other folder until the user re-authenticates.
      if (controller.inspectionMode && state.uri.path != '/') return '/';
      return null;
    },
    routes: [
      ShellRoute(
        builder: (context, state, child) =>
            AppShell(child: child, location: state.uri.toString()),
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/registry',
            builder: (context, state) => RegistryScreen(
              initialQuery: state.uri.queryParameters['q'],
              initialFilter: state.uri.queryParameters['filter'],
              initialDocType: state.uri.queryParameters['type'],
              initialCostWindowDays: int.tryParse(
                state.uri.queryParameters['costWindow'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: '/archive/routing',
            builder: (context, state) => const RoutingRulesScreen(),
          ),
          GoRoute(
            path: '/archive',
            builder: (context, state) => ArchiveShellScreen(
              initialFolderId: state.uri.queryParameters['folder'],
              initialQuery: state.uri.queryParameters['q'],
            ),
          ),
          GoRoute(
            path: '/inbox',
            builder: (context, state) => const InboxScreen(),
          ),
          GoRoute(
            path: '/doc/:id',
            builder: (context, state) {
              final docId = state.pathParameters['id'] ?? '';
              final attId = state.uri.queryParameters['att'];
              final tab = state.uri.queryParameters['tab'];
              return DocumentScreen(
                docId: docId,
                initialAttachmentId: attId,
                initialTab: tab,
              );
            },
          ),
          GoRoute(
            path: '/dossiers',
            builder: (context, state) => DossiersScreen(
              initialDossierId: state.uri.queryParameters['open'],
            ),
          ),
          GoRoute(
            path: '/reports',
            builder: (context, state) => const ReportsScreen(),
          ),
          GoRoute(
            path: '/matrix',
            builder: (context, state) => const ControlMatrixScreen(),
          ),
          GoRoute(
            path: '/audit',
            builder: (context, state) => const AuditScreen(),
          ),
          GoRoute(
            path: '/scan',
            builder: (context, state) =>
                ScannerScreen(attachToDocId: state.uri.queryParameters['doc']),
          ),
          GoRoute(
            path: '/calculator',
            builder: (context, state) => const DeadlineCalculatorScreen(),
          ),
          GoRoute(
            path: '/templates',
            builder: (context, state) => const TemplatesScreen(),
          ),
          GoRoute(
            path: '/tags',
            builder: (context, state) => const TagsScreen(),
          ),
          GoRoute(
            path: '/duplicates',
            builder: (context, state) => const DuplicatesScreen(),
          ),
          GoRoute(
            path: '/help',
            builder: (context, state) => const HelpScreen(),
          ),
          GoRoute(
            path: '/sync',
            builder: (context, state) => const SyncScreen(),
          ),
          GoRoute(
            path: '/trash',
            builder: (context, state) => const TrashScreen(),
          ),
          GoRoute(
            path: '/releases',
            builder: (context, state) => const ReleasesScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: '/web-access',
            builder: (context, state) => const WebAccessSettingsScreen(),
          ),
          GoRoute(
            path: '/power',
            builder: (context, state) => const PowerAndBridgeScreen(),
          ),
        ],
      ),
    ],
  );
}
