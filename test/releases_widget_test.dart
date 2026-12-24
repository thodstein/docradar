import 'dart:convert';
import 'dart:io';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/scope.dart';
import 'package:docradar/app/theme.dart';
import 'package:docradar/core/app_version.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/services/release_service.dart';
import 'package:docradar/services/update_service.dart';
import 'package:docradar/ui/screens/releases_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/widget_harness.dart';

class _FailingTransport implements UpdateTransport {
  @override
  Future<FetchedResource> fetch(
    Uri uri, {
    Map<String, String> headers = const {},
    int maxBytes = 512 * 1024,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    throw UpdateHttpException(
      'Нет соединения с сервером обновлений.',
      statusCode: null,
    );
  }

  @override
  Future<int> download(
    Uri uri,
    File target, {
    Map<String, String> headers = const {},
    required int maxBytes,
    int? expectedTotal,
    void Function(int received, int? total)? onProgress,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    throw UpdateHttpException('Нет соединения с сервером обновлений.');
  }
}

void main() {
  testWidgets(
    'ReleasesScreen shows cached releases offline, updates with error and fits narrow width',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('docradar_releases_ui_');
      addTearDown(() async {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final zip = [1, 2, 3, 4];
      final manifest = UpdateManifest(
        version: '99.2.0',
        buildNumber: 120,
        releasedAt: DateTime.utc(2026, 12, 24, 10),
        notes: 'Новая версия с исправлениями',
        files: {
          'windows': UpdateFileSpec(
            fileName: 'DocRadar-windows-x64-release.zip',
            sha256: 'a' * 64,
            sizeBytes: zip.length,
          ),
        },
      );
      final manifestRaw = jsonEncode(manifest.toJson());
      final release = ReleaseInfo.tryParse({
        'id': 42,
        'tag_name': 'auto-build-99.2.0-b120',
        'name': 'DocRadar 99.2.0',
        'body': 'Подробное описание релиза 99.2.0',
        'prerelease': true,
        'draft': false,
        'published_at': '2026-12-24T10:00:00Z',
        'html_url': 'https://github.com/thodstein/docradar/releases/tag/auto-build-99.2.0-b120',
        'assets': [
          {
            'name': 'docradar_update.json',
            'size': manifestRaw.length,
            'updated_at': '2026-12-24T10:05:00Z',
            'browser_download_url': 'https://github.com/thodstein/docradar/releases/download/auto-build-99.2.0-b120/docradar_update.json',
          },
          {
            'name': 'DocRadar-windows-x64-release.zip',
            'size': zip.length,
            'updated_at': '2026-12-24T10:05:00Z',
            'browser_download_url': 'https://github.com/thodstein/docradar/releases/download/auto-build-99.2.0-b120/DocRadar-windows-x64-release.zip',
          },
          {
            'name': 'DocRadar-android-release-universal.apk',
            'size': 2048,
            'updated_at': '2026-12-24T10:05:00Z',
            'browser_download_url': 'https://github.com/thodstein/docradar/releases/download/auto-build-99.2.0-b120/DocRadar-android-release-universal.apk',
          },
        ],
      })!;
      final snapshot = ReleaseSnapshot(
        releases: [release],
        fetchedAt: DateTime.utc(2026, 12, 24, 10),
        latestManifest: manifest,
        latestManifestRaw: manifestRaw,
        latestManifestTag: release.tagName,
      );
      final appDir = Directory(p.join(root.path, 'DocRadar'))
        ..createSync(recursive: true);
      File(p.join(appDir.path, 'releases_cache.json'))
          .writeAsStringSync(jsonEncode(snapshot.toJson()));

      final controller = (await tester.runAsync(() async {
        final c = AppController(
          rootDirOverride: root,
          secureStore: MemoryKeyStore(),
          kdfParams: KdfParams.fast,
          useLocalAuth: false,
          updateService: UpdateService(
            platformKeyOverride: 'windows',
            releaseService: ReleaseService(transport: _FailingTransport()),
          ),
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
      addTearDown(() async {
        try {
          if (controller.isUnlocked) await controller.lock();
        } catch (_) {}
        controller.dispose();
      });
      expect(controller.githubReleases, hasLength(1));

      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        AppScope(
          controller: controller,
          child: MaterialApp(
            theme: DocRadarTheme.light(),
            home: const ReleasesScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Релизы GitHub'), findsOneWidget);
      expect(
        find.text(
          'Текущая версия: $appVersionName (сборка $appVersionCode) · репозиторий thodstein/docradar',
        ),
        findsOneWidget,
      );
      expect(find.text('DocRadar 99.2.0'), findsOneWidget);
      expect(find.text('Доступно обновление'), findsOneWidget);
      expect(find.text('docradar_update.json'), findsOneWidget);
      expect(find.text('Проверить обновления'), findsOneWidget);
      expect(find.textContaining('сохранённые данные кэша'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Refresh fails -> offline error banner, cached list stays visible.
      await tester.runAsync(() async {
        await controller.refreshReleases();
      });
      await tester.pump();
      expect(find.textContaining('Нет связи с GitHub'), findsOneWidget);
      expect(find.text('DocRadar 99.2.0'), findsOneWidget);

      // Narrow mobile layout does not overflow.
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pump();
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
