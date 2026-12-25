import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/services/release_service.dart';
import 'package:docradar/services/update_service.dart';
import 'package:docradar/ui/screens/dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/widget_harness.dart';

class _FakeTransport implements UpdateTransport {
  @override
  Future<FetchedResource> fetch(
    Uri uri, {
    Map<String, String> headers = const {},
    int maxBytes = 512 * 1024,
    Duration timeout = const Duration(seconds: 15),
  }) async => throw const SocketException('offline');

  @override
  Future<int> download(
    Uri uri,
    File target, {
    Map<String, String> headers = const {},
    required int maxBytes,
    int? expectedTotal,
    void Function(int received, int? total)? onProgress,
    Duration timeout = const Duration(seconds: 30),
  }) async => throw const SocketException('offline');
}

Uint8List _zipBytes() {
  final archive = Archive()
    ..addFile(ArchiveFile('docradar.exe', 4, [1, 2, 3, 4]));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('docradar_dash_upd_');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets(
    'Dashboard shows one-click Обновить button, confirms in-place update preserving data, and runs updater',
    (tester) async {
      final updateDir = Directory(p.join(root.path, 'updates'))
        ..createSync(recursive: true);
      final zip = _zipBytes();
      File(p.join(updateDir.path, 'DocRadar-windows-x64-release.zip'))
          .writeAsBytesSync(zip);
      File(p.join(updateDir.path, updateManifestFileName)).writeAsStringSync(
        jsonEncode({
          'format': 1,
          'version': '99.0.0',
          'build_number': 99,
          'released_at': '2026-12-25T12:00:00Z',
          'notes': 'Тестовое обновление сверху',
          'files': {
            'windows': {
              'file_name': 'DocRadar-windows-x64-release.zip',
              'size': zip.length,
              'sha256': sha256.convert(zip).toString(),
            },
          },
        }),
      );

      var updaterCalled = false;
      var exitedCode = -1;
      final svc = UpdateService(
        platformKeyOverride: 'windows',
        transport: _FakeTransport(),
        windowsUpdater: (cand, dir, pid) async {
          updaterCalled = true;
          return true;
        },
        exitApp: (code) => exitedCode = code,
      );

      final controller = (await tester.runAsync(() async {
        final c = AppController(
          rootDirOverride: root,
          secureStore: MemoryKeyStore(),
          kdfParams: KdfParams.fast,
          useLocalAuth: false,
          updateService: svc,
        );
        await c.init();
        await c.updateSettings((s) {
          s.autoUpdateEnabled = false;
          s.autoUpdateOnlineEnabled = false;
          s.autoUpdateFolder = updateDir.path;
        });
        await c.createVault('Correct-Horse-9');
        c.acknowledgeRecoveryKey();
        await c.repo.createDocument(
          const DocumentDraft(title: 'Важный документ пользователя'),
        );
        await c.refresh();
        return c;
      }))!;
      addTearDown(() => controller.dispose());

      // Check narrow mobile width (390x844) without overflow.
      await tester.binding.setSurfaceSize(const Size(390, 844));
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
      expect(find.byKey(const Key('dashboard-update-button')), findsOneWidget);
      expect(find.text('Обновить'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Check desktop width (1280x860) and trigger 1-click update.
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('dashboard-update-button')));
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 25));
        if (find.text('Установить обновление 99.0.0?').evaluate().isNotEmpty) {
          break;
        }
      }

      expect(find.text('Установить обновление 99.0.0?'), findsOneWidget);
      expect(find.textContaining('поверх текущей версии'), findsOneWidget);
      expect(find.textContaining('полностью сохранятся'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Установить'),
        ),
      );
      for (var i = 0; i < 80 && exitedCode != 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }

      expect(updaterCalled, isTrue);
      expect(exitedCode, 0);
      expect(controller.isUnlocked, isFalse);

      // Unmount widget tree before reopening vault to verify data preservation.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      await tester.runAsync(() async {
        await controller.unlock('Correct-Horse-9');
        expect(
          controller.visibleViews.map((v) => v.title),
          contains('Важный документ пользователя'),
        );
        await controller.lock();
        await controller.db?.close();
      });
    },
  );
}
