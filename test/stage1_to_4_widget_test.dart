import 'dart:io';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/platform/app_paths_resolver.dart';
import 'package:docradar/features/archive/presentation/archive_mobile_screen.dart';
import 'package:docradar/features/archive/presentation/routing_rules_screen.dart';
import 'package:docradar/ui/screens/sync_screen.dart';
import 'package:docradar/ui/widgets/duplicate_resolution_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/widget_harness.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('docradar_s14_');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets(
    'Mobile Archive scope chips, Portable WebDAV banner, Duplicate dialog & AI Routing card work',
    (tester) async {
      final resolver = AppPathsResolver.resolve(
        executablePath: '${root.path}/docradar.exe',
        markerExists: true,
        portableDataOverride: Directory('${root.path}/data'),
      );
      final controller = (await tester.runAsync(() async {
        final c = AppController(
          pathsResolver: resolver,
          secureStore: MemoryKeyStore(),
          kdfParams: KdfParams.fast,
          useLocalAuth: false,
        );
        await c.init();
        await c.updateSettings((s) {
          s.autoUpdateEnabled = false;
          s.autoUpdateOnlineEnabled = false;
        });
        await c.createVault('Correct-Horse-9');
        c.acknowledgeRecoveryKey();
        return c;
      }))!;
      addTearDown(() => controller.dispose());

      // 1. Mobile Archive scope chips fit at 390x844.
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            theme: DocRadarTheme.light(),
            home: const Scaffold(body: ArchiveMobileScreen()),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('mobile-scope-folder')), findsOneWidget);
      expect(find.byKey(const Key('mobile-scope-archive')), findsOneWidget);
      expect(find.byKey(const Key('mobile-scope-all')), findsOneWidget);
      await tester.tap(find.byKey(const Key('mobile-scope-all')));
      await tester.pump();
      expect(tester.takeException(), isNull);

      // 2. Portable WebDAV HTTPS banner shows on SyncScreen.
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            theme: DocRadarTheme.light(),
            home: const Scaffold(body: SyncScreen()),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('portable-webdav-banner')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3. AI Routing card switches modes and presets cleanly.
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            theme: DocRadarTheme.light(),
            home: const Scaffold(body: RoutingRulesScreen()),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('ai-routing-card')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-mode-local')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(find.byKey(const Key('ai-preset-ollama')), findsOneWidget);
      expect(find.byKey(const Key('ai-redact-pii-switch')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 4. Duplicate resolution 3-way dialog returns chosen action.
      DuplicateResolutionAction? chosen;
      await tester.pumpWidget(
        MaterialApp(
          theme: DocRadarTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  chosen = await showDuplicateResolutionDialog(
                    ctx,
                    filename: 'scan.pdf',
                    existingTitle: 'Акт ПБ',
                    existingFolderPath: 'ПБ / 2026',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dup-action-skip')), findsOneWidget);
      expect(find.byKey(const Key('dup-action-open')), findsOneWidget);
      expect(find.byKey(const Key('dup-action-add')), findsOneWidget);
      await tester.tap(find.byKey(const Key('dup-action-add')));
      await tester.pumpAndSettle();
      expect(chosen, DuplicateResolutionAction.addAnyway);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() async {
        await controller.lock();
        await controller.db?.close();
      });
    },
  );
}
