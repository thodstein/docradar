import 'dart:io';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/ui/screens/dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/widget_harness.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('docradar_web_one_click_');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets(
    'Dashboard one-click Веб-сервер button starts keep-alive local server, shows PIN dialog, and stops cleanly',
    (tester) async {
      final controller = (await tester.runAsync(() async {
        final c = AppController(
          rootDirOverride: root,
          secureStore: MemoryKeyStore(),
          kdfParams: KdfParams.fast,
          useLocalAuth: false,
        );
        await c.init();
        await c.updateSettings((s) {
          s.autoUpdateEnabled = false;
          s.autoUpdateOnlineEnabled = false;
          // Use tailscale mode with no daemon so the tunnel attempt finishes
          // fast offline without downloading cloudflared.exe during unit tests.
          s.webAccessMode = 'tailscale';
          s.webAccessPort = 0;
        });
        await c.createVault('Correct-Horse-9');
        c.acknowledgeRecoveryKey();
        return c;
      }))!;
      addTearDown(() => controller.dispose());

      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            theme: DocRadarTheme.light(),
            home: const Scaffold(body: DashboardScreen()),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('dashboard-web-server-button')),
        findsOneWidget,
      );
      expect(find.text('Веб-сервер'), findsOneWidget);
      expect(controller.webAccessActive, isFalse);

      // Single click starts local server + keep-alive supervisor.
      await tester.tap(find.byKey(const Key('dashboard-web-server-button')));
      for (var i = 0; i < 120; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 25));
        if (controller.webAccessServerRunning && !controller.webAccessBusy) {
          break;
        }
      }

      expect(controller.webAccessServerRunning, isTrue);
      expect(controller.webAccessKeepAlive, isTrue);
      expect(controller.webAccessLocalUrl, isNotNull);

      // Live active banner appears directly on Dashboard.
      await tester.pump();
      expect(find.byKey(const Key('dashboard-web-banner')), findsOneWidget);
      expect(
        find.byKey(const Key('dashboard-web-banner-stop')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // Tapping header button opens status dialog with PIN, local URL and stop button.
      await tester.tap(find.byKey(const Key('dashboard-web-server-button')));
      await tester.pump();
      expect(find.text('Веб-сервер DocRadar'), findsOneWidget);
      expect(find.textContaining('PIN веб-сессии:'), findsOneWidget);
      expect(
        find.textContaining(controller.webAccessLocalUrl!),
        findsWidgets,
      );
      expect(
        find.textContaining('Автоподдержание включено'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('dashboard-web-server-stop')),
        findsOneWidget,
      );

      // Explicit stop shuts down server, supervisor and keep-alive flag.
      await tester.tap(find.byKey(const Key('dashboard-web-server-stop')));
      for (var i = 0; i < 80 && controller.webAccessActive; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(controller.webAccessActive, isFalse);
      expect(controller.webAccessServerRunning, isFalse);
      expect(controller.webAccessKeepAlive, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() async {
        await controller.lock();
        await controller.db?.close();
      });
    },
  );
}
