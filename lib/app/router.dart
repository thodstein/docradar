import 'package:go_router/go_router.dart';

import '../ui/screens/dashboard_screen.dart';
import '../ui/screens/document_screen.dart';
import '../ui/screens/dossiers_screen.dart';
import '../ui/screens/inbox_screen.dart';
import '../ui/screens/registry_screen.dart';
import '../ui/screens/reports_screen.dart';
import '../ui/screens/settings_screen.dart';
import '../ui/screens/sync_screen.dart';
import '../ui/screens/trash_screen.dart';
import '../ui/shell.dart';
import 'app_controller.dart';

GoRouter createAppRouter(AppController controller, {String initialLocation = '/'}) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child, location: state.uri.toString()),
        routes: [
          GoRoute(path: '/', builder: (context, state) => const DashboardScreen()),
          GoRoute(
            path: '/registry',
            builder: (context, state) => RegistryScreen(
              initialQuery: state.uri.queryParameters['q'],
              initialFilter: state.uri.queryParameters['filter'],
              initialDocType: state.uri.queryParameters['type'],
            ),
          ),
          GoRoute(path: '/inbox', builder: (context, state) => const InboxScreen()),
          GoRoute(
            path: '/doc/:id',
            builder: (context, state) {
              final docId = state.pathParameters['id'] ?? '';
              final attId = state.uri.queryParameters['att'];
              return DocumentScreen(docId: docId, initialAttachmentId: attId);
            },
          ),
          GoRoute(
            path: '/dossiers',
            builder: (context, state) => DossiersScreen(initialDossierId: state.uri.queryParameters['open']),
          ),
          GoRoute(path: '/reports', builder: (context, state) => const ReportsScreen()),
          GoRoute(path: '/sync', builder: (context, state) => const SyncScreen()),
          GoRoute(path: '/trash', builder: (context, state) => const TrashScreen()),
          GoRoute(path: '/settings', builder: (context, state) => const SettingsScreen()),
        ],
      ),
    ],
  );
}
