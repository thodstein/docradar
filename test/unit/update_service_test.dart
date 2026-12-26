import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/settings.dart';
import 'package:docradar/core/app_version.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/services/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/widget_harness.dart';

Uint8List _zipBytes(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach(
    (name, bytes) => archive.addFile(ArchiveFile(name, bytes.length, bytes)),
  );
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

Map<String, dynamic> _entry(String name, List<int> bytes) => {
  'file_name': name,
  'size': bytes.length,
  'sha256': sha256.convert(bytes).toString(),
};

String _manifest({
  String version = '99.0.0',
  int build = 99,
  required Map<String, dynamic> files,
  String notes = 'Тестовое обновление',
}) => jsonEncode({
  'format': 1,
  'version': version,
  'build_number': build,
  'released_at': '2026-12-22T10:00:00Z',
  'notes': notes,
  'files': files,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('App version', () {
    test('app_version.dart matches pubspec.yaml version', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(
        r'^version:\s*([^\s+]+)\+(\d+)\s*$',
        multiLine: true,
      ).firstMatch(pubspec);
      expect(
        match,
        isNotNull,
        reason: 'pubspec.yaml must contain version: X.Y.Z+N',
      );
      expect(match!.group(1), appVersionName);
      expect(int.parse(match.group(2)!), appVersionCode);
    });

    test('version comparison handles numeric segments and build numbers', () {
      expect(compareVersionNames('1.2.0', '1.10.0'), lessThan(0));
      expect(compareVersionNames('1.1.0', '1.1.0'), 0);
      expect(compareVersionNames('2.0.0', '1.9.9'), greaterThan(0));
      expect(
        isNewerAppVersion(
          candidateVersion: '1.2.0',
          candidateBuild: 1,
          currentVersion: '1.1.0',
          currentBuild: 2,
        ),
        isTrue,
      );
      expect(
        isNewerAppVersion(
          candidateVersion: appVersionName,
          candidateBuild: appVersionCode + 1,
        ),
        isTrue,
      );
      expect(
        isNewerAppVersion(
          candidateVersion: appVersionName,
          candidateBuild: appVersionCode,
        ),
        isFalse,
      );
      expect(
        isNewerAppVersion(candidateVersion: '0.9.9', candidateBuild: 999),
        isFalse,
      );
    });
  });

  group('UpdateManifest', () {
    test('parses valid manifest and rejects malformed or unsafe entries', () {
      final zip = _zipBytes({
        'docradar.exe': [1, 2, 3],
      });
      final good = UpdateManifest.tryParse(
        _manifest(
          files: {
            'windows': _entry('DocRadar-windows-x64-release.zip', zip),
            'android': _entry('DocRadar-android-release-universal.apk', [
              1,
              2,
              3,
              4,
            ]),
          },
        ),
      );
      expect(good, isNotNull);
      expect(good!.version, '99.0.0');
      expect(good.buildNumber, 99);
      expect(good.files.keys, containsAll(['windows', 'android']));
      expect(good.files['windows']!.sha256, sha256.convert(zip).toString());
      expect(good.releasedAt, DateTime.utc(2026, 12, 22, 10));

      // Invalid format, version, hash, size or path traversal.
      expect(UpdateManifest.tryParse('not json'), isNull);
      expect(
        UpdateManifest.tryParse(
          jsonEncode({
            'format': 2,
            'version': '2.0.0',
            'build_number': 1,
            'files': {
              'windows': _entry('a.zip', [1]),
            },
          }),
        ),
        isNull,
      );
      expect(
        UpdateManifest.tryParse(
          _manifest(
            version: 'two',
            files: {
              'windows': _entry('a.zip', [1]),
            },
          ),
        ),
        isNull,
      );
      expect(
        UpdateManifest.tryParse(
          _manifest(
            files: {
              'windows': {
                'file_name': '../evil.zip',
                'sha256': 'a' * 64,
                'size': 1,
              },
            },
          ),
        ),
        isNull,
      );
      expect(
        UpdateManifest.tryParse(
          _manifest(
            files: {
              'windows': {'file_name': 'a.zip', 'sha256': 'xyz', 'size': 1},
            },
          ),
        ),
        isNull,
      );
      expect(
        UpdateManifest.tryParse(
          _manifest(
            files: {
              'windows': {'file_name': 'a.zip', 'sha256': 'a' * 64, 'size': -1},
            },
          ),
        ),
        isNull,
      );
      expect(UpdateManifest.tryParse(_manifest(files: {})), isNull);
      expect(UpdateFileSpec.isSafeFileName('sub/dir.zip'), isFalse);
      expect(UpdateFileSpec.isSafeFileName('C:\\evil.zip'), isFalse);
      expect(UpdateFileSpec.isSafeFileName('ok-file_1.2.zip'), isTrue);
    });
  });

  group('UpdateService.checkFolder', () {
    late Directory root;
    late Directory folder;
    late Uint8List zipBytes;

    setUp(() {
      root = Directory.systemTemp.createTempSync('docradar_update_test_');
      folder = Directory(p.join(root.path, 'updates'))
        ..createSync(recursive: true);
      zipBytes = _zipBytes({
        'docradar.exe': [1, 2, 3, 4],
        'data/flutter_assets/app.so': [5, 6, 7],
      });
      File(p.join(folder.path, 'DocRadar-windows-x64-release.zip'))
          .writeAsBytesSync(zipBytes);
      File(p.join(folder.path, 'DocRadar-android-release-universal.apk'))
          .writeAsBytesSync([9, 8, 7, 6]);
      File(p.join(folder.path, updateManifestFileName)).writeAsStringSync(
        _manifest(
          files: {
            'windows': _entry('DocRadar-windows-x64-release.zip', zipBytes),
            'android': _entry('DocRadar-android-release-universal.apk', [
              9,
              8,
              7,
              6,
            ]),
          },
        ),
      );
    });

    tearDown(() {
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('finds a newer verified update; reports upToDate, missing, size and hash mismatches', () async {
      final svc = UpdateService(platformKeyOverride: 'windows');
      final ok = await svc.checkFolder(folder);
      expect(ok.status, UpdateCheckStatus.updateAvailable);
      expect(ok.hasUpdate, isTrue);
      expect(ok.candidate!.version, '99.0.0');
      expect(ok.candidate!.buildNumber, 99);
      expect(ok.candidate!.spec.fileName, 'DocRadar-windows-x64-release.zip');
      expect(ok.candidate!.spec.sha256, sha256.convert(zipBytes).toString());

      // Android platform picks the APK entry.
      final android = UpdateService(platformKeyOverride: 'android');
      final androidRes = await android.checkFolder(folder);
      expect(
        androidRes.candidate!.spec.fileName,
        'DocRadar-android-release-universal.apk',
      );

      // Unsupported platform.
      final linux = UpdateService(platformKeyOverride: 'linux');
      final linuxRes = await linux.checkFolder(folder);
      expect(linuxRes.status, UpdateCheckStatus.unsupportedPlatform);

      // Current or older version -> upToDate.
      File(p.join(folder.path, updateManifestFileName)).writeAsStringSync(
        _manifest(
          version: appVersionName,
          build: appVersionCode,
          files: {
            'windows': _entry('DocRadar-windows-x64-release.zip', zipBytes),
          },
        ),
      );
      expect(
        (await svc.checkFolder(folder)).status,
        UpdateCheckStatus.upToDate,
      );

      // Missing file.
      File(p.join(folder.path, updateManifestFileName)).writeAsStringSync(
        _manifest(files: {'windows': _entry('missing.zip', zipBytes)}),
      );
      expect(
        (await svc.checkFolder(folder)).status,
        UpdateCheckStatus.missingFile,
      );

      // Size mismatch (manifest says 2 bytes, file is longer).
      File(p.join(folder.path, updateManifestFileName)).writeAsStringSync(
        _manifest(
          files: {
            'windows': {
              'file_name': 'DocRadar-windows-x64-release.zip',
              'size': 2,
              'sha256': sha256.convert(zipBytes).toString(),
            },
          },
        ),
      );
      expect(
        (await svc.checkFolder(folder)).status,
        UpdateCheckStatus.sizeMismatch,
      );

      // Hash mismatch (tampered file after manifest was created).
      File(p.join(folder.path, 'DocRadar-windows-x64-release.zip'))
          .writeAsBytesSync([...zipBytes, 0]);
      File(p.join(folder.path, updateManifestFileName)).writeAsStringSync(
        _manifest(
          files: {
            'windows': {
              'file_name': 'DocRadar-windows-x64-release.zip',
              'size': zipBytes.length + 1,
              'sha256': '0' * 64,
            },
          },
        ),
      );
      expect(
        (await svc.checkFolder(folder)).status,
        UpdateCheckStatus.hashMismatch,
      );

      // Invalid manifest / no manifest.
      File(p.join(folder.path, updateManifestFileName))
          .writeAsStringSync('{broken');
      expect(
        (await svc.checkFolder(folder)).status,
        UpdateCheckStatus.invalidManifest,
      );
      File(p.join(folder.path, updateManifestFileName)).deleteSync();
      expect(
        (await svc.checkFolder(folder)).status,
        UpdateCheckStatus.noManifest,
      );
      expect(
        (await svc.checkFolder(Directory(p.join(root.path, 'absent')))).status,
        UpdateCheckStatus.noManifest,
      );
    });

    test(
      're-checks SHA-256 before installation and rejects changed files',
      () async {
        final svc = UpdateService(
          platformKeyOverride: 'windows',
          windowsUpdater: (c, d, p) async => true,
          exitApp: (_) {},
        );
        final res = await svc.checkFolder(folder);
        final cand = res.candidate!;
        File(p.join(folder.path, 'DocRadar-windows-x64-release.zip'))
            .writeAsBytesSync([...zipBytes, 42]);
        final out = await svc.installUpdate(
          cand,
          appDir: root,
          beforeExit: () async {},
        );
        expect(out.ok, isFalse);
        expect(out.message, contains('изменился после проверки'));
      },
    );
  });

  group('Update installers', () {
    test(
      'Android install copies APK to cache folder and maps installer statuses',
      () async {
        final root = Directory.systemTemp.createTempSync(
          'docradar_update_android_',
        );
        final folder = Directory(p.join(root.path, 'updates'))
          ..createSync(recursive: true);
        final apk = [1, 2, 3, 4, 5];
        File(p.join(folder.path, 'DocRadar-android-release-universal.apk'))
            .writeAsBytesSync(apk);
        File(p.join(folder.path, updateManifestFileName)).writeAsStringSync(
          _manifest(
            files: {
              'android': _entry('DocRadar-android-release-universal.apk', apk),
            },
          ),
        );
        addTearDown(() {
          try {
            root.deleteSync(recursive: true);
          } catch (_) {}
          try {
            Directory(p.join(Directory.systemTemp.path, 'docradar_updates'))
                .deleteSync(recursive: true);
          } catch (_) {}
        });

        String? invokedPath;
        String reply = 'started';
        final svc = UpdateService(
          platformKeyOverride: 'android',
          androidInstaller: (path) async {
            invokedPath = path;
            return reply;
          },
        );
        final cand = (await svc.checkFolder(folder)).candidate!;
        var beforeExitCalled = false;
        final ok = await svc.installUpdate(
          cand,
          appDir: root,
          beforeExit: () async => beforeExitCalled = true,
        );
        expect(ok.ok, isTrue);
        expect(ok.restarting, isFalse);
        expect(invokedPath, isNotNull);
        expect(
          p.basename(invokedPath!),
          'DocRadar-android-release-universal.apk',
        );
        expect(p.basename(p.dirname(invokedPath!)), 'docradar_updates');
        expect(File(invokedPath!).readAsBytesSync(), apk);
        expect(beforeExitCalled, isFalse);

        reply = 'permission_required';
        final perm = await svc.installUpdate(
          cand,
          appDir: root,
          beforeExit: () async {},
        );
        expect(perm.ok, isFalse);
        expect(perm.permissionRequired, isTrue);
        expect(perm.message, contains('неизвестных источников'));

        reply = 'error: boom';
        final bad = await svc.installUpdate(
          cand,
          appDir: root,
          beforeExit: () async {},
        );
        expect(bad.ok, isFalse);
        expect(bad.message, contains('boom'));
      },
    );

    test(
      'Windows updater injects beforeExit/exit and unsafe ZIPs are rejected',
      () async {
        final root = Directory.systemTemp.createTempSync(
          'docradar_update_win_',
        );
        final folder = Directory(p.join(root.path, 'updates'))
          ..createSync(recursive: true);
        final zip = _zipBytes({
          'docradar.exe': [1, 2, 3],
        });
        File(p.join(folder.path, 'DocRadar-windows-x64-release.zip'))
            .writeAsBytesSync(zip);
        File(p.join(folder.path, updateManifestFileName)).writeAsStringSync(
          _manifest(
            files: {'windows': _entry('DocRadar-windows-x64-release.zip', zip)},
          ),
        );
        addTearDown(() {
          try {
            root.deleteSync(recursive: true);
          } catch (_) {}
        });

        expect(UpdateService.isSafeUpdateZip(zip), isTrue);
        expect(
          UpdateService.isSafeUpdateZip(
            _zipBytes({
              '../evil.txt': [1],
            }),
          ),
          isFalse,
        );
        expect(
          UpdateService.isSafeUpdateZip(
            _zipBytes({
              '/abs.txt': [1],
            }),
          ),
          isFalse,
        );
        expect(
          UpdateService.isSafeUpdateZip(Uint8List.fromList([1, 2, 3])),
          isFalse,
        );

        var updaterCalled = false;
        var exitedWith = -1;
        var beforeExitCalled = false;
        final svc = UpdateService(
          platformKeyOverride: 'windows',
          windowsUpdater: (candidate, appDir, processId) async {
            updaterCalled = true;
            expect(candidate.version, '99.0.0');
            expect(appDir.path, root.path);
            return true;
          },
          exitApp: (code) => exitedWith = code,
        );
        final cand = (await svc.checkFolder(folder)).candidate!;
        final res = await svc.installUpdate(
          cand,
          appDir: root,
          beforeExit: () async => beforeExitCalled = true,
        );
        expect(res.ok, isTrue);
        expect(res.restarting, isTrue);
        expect(updaterCalled, isTrue);
        expect(beforeExitCalled, isTrue);
        expect(exitedWith, 0);
        expect(UpdateService.windowsUpdaterEncodedCommand, isNotEmpty);
      },
    );

    test(
      'Windows updater script updates app binaries in place while preserving portable/user data',
      () async {
        final root = Directory.systemTemp.createTempSync(
          'docradar_ps_inplace_',
        );
        addTearDown(() {
          try {
            root.deleteSync(recursive: true);
          } catch (_) {}
        });
        final targetDir = Directory(p.join(root.path, 'app'))
          ..createSync(recursive: true);
        final stageDir = Directory(p.join(root.path, 'staged'))
          ..createSync(recursive: true);

        void writeText(Directory base, String rel, String content) {
          final f = File(p.join(base.path, rel));
          f.parent.createSync(recursive: true);
          f.writeAsStringSync(content);
        }

        // Existing Portable installation (v1 binaries + user data).
        writeText(targetDir, 'docradar.exe', 'EXE_V1');
        writeText(targetDir, 'data/flutter_assets/app.so', 'APP_V1');
        writeText(targetDir, 'web_client/index.html', 'WEB_V1');
        writeText(targetDir, 'portable.mode', 'PORTABLE_MARKER');
        writeText(targetDir, 'data/vault/docradar.db', 'USER_DB');
        writeText(targetDir, 'data/vault/blobs/b1.enc', 'USER_BLOB');
        writeText(targetDir, 'data/config.json', 'USER_CFG');
        writeText(targetDir, 'data/secrets.enc', 'USER_SEC');
        writeText(targetDir, 'data/backups/b.drbackup', 'USER_BAK');

        // Update ZIP with v2 binaries AND conflicting user-data paths.
        final zipBytes = _zipBytes({
          'docradar.exe': utf8.encode('EXE_V2'),
          'data/flutter_assets/app.so': utf8.encode('APP_V2'),
          'web_client/index.html': utf8.encode('WEB_V2'),
          'data/vault/docradar.db': utf8.encode('EVIL_DB'),
          'data/config.json': utf8.encode('EVIL_CFG'),
          'portable.mode': utf8.encode('EVIL_MARKER'),
        });
        final zipFile = File(p.join(stageDir.path, 'update.zip'))
          ..writeAsBytesSync(zipBytes);
        final logFile = File(p.join(stageDir.path, 'update_log.txt'));

        final result = await Process.run(
          'powershell.exe',
          [
            '-NoProfile',
            '-NonInteractive',
            '-ExecutionPolicy',
            'Bypass',
            '-EncodedCommand',
            UpdateService.windowsUpdaterEncodedCommand,
          ],
          environment: {
            'DOCRADAR_UPDATE_PID': '999999',
            'DOCRADAR_UPDATE_ZIP': zipFile.path,
            'DOCRADAR_UPDATE_TARGET': targetDir.path,
            'DOCRADAR_UPDATE_EXE': p.join(targetDir.path, 'docradar.exe'),
            'DOCRADAR_UPDATE_LOG': logFile.path,
            'DOCRADAR_UPDATE_PORTABLE': '1',
            'DOCRADAR_UPDATE_NO_LAUNCH': '1',
          },
        );
        expect(
          result.exitCode,
          0,
          reason:
              'stderr: ${result.stderr}\nlog: ${logFile.existsSync() ? logFile.readAsStringSync() : ''}',
        );

        // App binaries/assets updated in place to v2.
        expect(
          File(p.join(targetDir.path, 'docradar.exe')).readAsStringSync(),
          'EXE_V2',
        );
        expect(
          File(
            p.join(targetDir.path, 'data/flutter_assets/app.so'),
          ).readAsStringSync(),
          'APP_V2',
        );
        expect(
          File(
            p.join(targetDir.path, 'web_client/index.html'),
          ).readAsStringSync(),
          'WEB_V2',
        );

        // Every user-data file preserved byte-for-byte.
        expect(
          File(p.join(targetDir.path, 'portable.mode')).readAsStringSync(),
          'PORTABLE_MARKER',
        );
        expect(
          File(
            p.join(targetDir.path, 'data/vault/docradar.db'),
          ).readAsStringSync(),
          'USER_DB',
        );
        expect(
          File(
            p.join(targetDir.path, 'data/vault/blobs/b1.enc'),
          ).readAsStringSync(),
          'USER_BLOB',
        );
        expect(
          File(p.join(targetDir.path, 'data/config.json')).readAsStringSync(),
          'USER_CFG',
        );
        expect(
          File(p.join(targetDir.path, 'data/secrets.enc')).readAsStringSync(),
          'USER_SEC',
        );
        expect(
          File(
            p.join(targetDir.path, 'data/backups/b.drbackup'),
          ).readAsStringSync(),
          'USER_BAK',
        );

        // Staged zip/extract cleaned up.
        expect(zipFile.existsSync(), isFalse);
        expect(Directory(p.join(stageDir.path, 'extract')).existsSync(), isFalse);
      },
      skip: !Platform.isWindows,
    );
  });

  group('AppController offline auto-update and calendar update', () {
    const password = 'Correct-Horse-9';

    test('auto-check on unlock finds verified update, installs with fake Windows updater and locks vault', () async {
      final root = Directory.systemTemp.createTempSync('docradar_ctrl_update_');
      final folder = Directory(p.join(root.path, 'incoming_updates'))
        ..createSync(recursive: true);
      final zip = _zipBytes({
        'docradar.exe': [1, 2, 3, 4],
      });
      File(p.join(folder.path, 'DocRadar-windows-x64-release.zip'))
          .writeAsBytesSync(zip);
      File(p.join(folder.path, updateManifestFileName)).writeAsStringSync(
        _manifest(
          files: {'windows': _entry('DocRadar-windows-x64-release.zip', zip)},
        ),
      );

      var updaterCalled = false;
      var exitedWith = -1;
      final svc = UpdateService(
        platformKeyOverride: 'windows',
        windowsUpdater: (candidate, appDir, processId) async {
          updaterCalled = true;
          return true;
        },
        exitApp: (code) => exitedWith = code,
      );
      final controller = AppController(
        rootDirOverride: root,
        secureStore: MemoryKeyStore(),
        kdfParams: KdfParams.fast,
        useLocalAuth: false,
        updateService: svc,
      );
      addTearDown(() async {
        try {
          if (controller.isUnlocked) await controller.lock();
        } catch (_) {}
        controller.dispose();
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      await controller.init();
      await controller.updateSettings((s) {
        s.autoUpdateEnabled = true;
        s.autoUpdateFolder = folder.path;
        s.autoUpdateAutoInstall = false;
      });
      expect(await controller.createVault(password), isNotNull);
      controller.acknowledgeRecoveryKey();
      expect(controller.isUnlocked, isTrue);

      // Wait for the automatic check scheduled by _afterUnlock.
      final sw = Stopwatch()..start();
      while (controller.availableUpdate == null &&
          sw.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(controller.availableUpdate, isNotNull);
      expect(controller.availableUpdate!.version, '99.0.0');
      expect(controller.updateCheck!.hasUpdate, isTrue);
      expect(controller.lastUpdateCheckAt, isNotNull);

      final result = await controller.installAvailableUpdate();
      expect(result.ok, isTrue);
      expect(result.restarting, isTrue);
      expect(updaterCalled, isTrue);
      expect(exitedWith, 0);
      expect(
        controller.isUnlocked,
        isFalse,
        reason: 'vault is locked before the updater restarts the app',
      );
    });

    test('imports local production calendar update and auto-loads calendar_update.json', () async {
      final root = Directory.systemTemp.createTempSync(
        'docradar_calendar_update_',
      );
      final appDir = Directory(p.join(root.path, 'DocRadar'))
        ..createSync(recursive: true);
      const initialJson =
          '{"country":"RU","years":{"2029":{"holidays":["2029-01-09"],"working_weekends":["2029-04-28"],"short_days":[]}}}';
      File(p.join(appDir.path, 'calendar_update.json'))
          .writeAsStringSync(initialJson);

      final controller = AppController(
        rootDirOverride: root,
        secureStore: MemoryKeyStore(),
        kdfParams: KdfParams.fast,
        useLocalAuth: false,
        updateService: UpdateService(platformKeyOverride: 'windows'),
      );
      addTearDown(() {
        try {
          if (controller.isUnlocked) controller.lock();
        } catch (_) {}
        controller.dispose();
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      await controller.init();
      expect(controller.calendar.hasYear(2029), isTrue);
      expect(controller.calendar.isHoliday(DateTime(2029, 1, 9)), isTrue);
      expect(controller.calendar.isWorkday(DateTime(2029, 4, 28)), isTrue);

      const nextJson =
          '{"country":"RU","years":{"2030":{"holidays":["2030-01-07"],"working_weekends":[],"short_days":[]}}}';
      final source = File(p.join(root.path, 'next_calendar.json'))
        ..writeAsStringSync(nextJson);
      final err = await controller.importCalendarUpdate(source);
      expect(err, isNull);
      expect(controller.calendar.hasYear(2030), isTrue);
      expect(controller.calendar.isHoliday(DateTime(2030, 1, 7)), isTrue);
      expect(
        controller.calendar.hasYear(2029),
        isTrue,
        reason: 'bundled/previous years are preserved by merge',
      );

      final bad = File(p.join(root.path, 'bad_calendar.json'))
        ..writeAsStringSync('{"country":"RU","years":{}}');
      final badErr = await controller.importCalendarUpdate(bad);
      expect(badErr, isNotNull);
      final broken = File(p.join(root.path, 'broken.json'))
        ..writeAsStringSync('not json');
      expect(
        await controller.importCalendarUpdate(broken),
        contains('Не удалось'),
      );
    });

    test('settings persist offline auto-update preferences', () async {
      final root = Directory.systemTemp.createTempSync(
        'docradar_settings_update_',
      );
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final file = File(p.join(root.path, 'settings.json'));
      final s = AppSettings()
        ..autoUpdateEnabled = false
        ..autoUpdateFolder = r'D:\Updates\DocRadar'
        ..autoUpdateAutoInstall = true
        ..autoUpdateOnlineEnabled = false
        ..autoUpdateMirrorUrl = 'https://mirror.example.com/docradar/';
      await s.save(file);
      final loaded = AppSettings.load(file);
      expect(loaded.autoUpdateEnabled, isFalse);
      expect(loaded.autoUpdateFolder, r'D:\Updates\DocRadar');
      expect(loaded.autoUpdateAutoInstall, isTrue);
      expect(loaded.autoUpdateOnlineEnabled, isFalse);
      expect(
        loaded.autoUpdateMirrorUrl,
        'https://mirror.example.com/docradar/',
      );
      // Defaults for an older settings file: auto-check on, auto-install off,
      // background online checks on, no mirror configured.
      final old = AppSettings.fromJson({'theme_mode': 'dark'});
      expect(old.autoUpdateEnabled, isTrue);
      expect(old.autoUpdateFolder, '');
      expect(old.autoUpdateAutoInstall, isFalse);
      expect(old.autoUpdateOnlineEnabled, isTrue);
      expect(old.autoUpdateMirrorUrl, '');
    });
  });

  group('Manifest-free local folder & single-file updates (1.5.2+18)', () {
    test('normalizeUpdatePath strips surrounding quotes and whitespace', () {
      expect(normalizeUpdatePath(r'  "D:\Updates\DocRadar"  '), r'D:\Updates\DocRadar');
      expect(normalizeUpdatePath(r"'D:\Updates\DocRadar'"), r'D:\Updates\DocRadar');
      expect(normalizeUpdatePath(r'D:\Updates\DocRadar'), r'D:\Updates\DocRadar');
      expect(normalizeUpdatePath('   '), '');
    });

    test('Windows manifest-free folder detects newer DocRadar ZIP, ignores junk, and reports upToDate', () async {
      final root = Directory.systemTemp.createTempSync('docradar_direct_win_');
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final folder = Directory(p.join(root.path, 'updates'))..createSync();
      // Unrelated ZIP must be ignored/rejected.
      File(p.join(folder.path, 'photos.zip')).writeAsBytesSync(
        _zipBytes({
          'cat.jpg': [1, 2, 3],
        }),
      );
      final svc = UpdateService(platformKeyOverride: 'windows');
      final junkOnly = await svc.checkSources(
        localFolder: folder,
        includeMirror: false,
        includeGitHub: false,
      );
      expect(junkOnly.hasUpdate, isFalse);

      // Valid wrapped DocRadar Portable ZIP with web_client/version.json (newer).
      final validZip = _zipBytes({
        'DocRadar_Portable_Win64/docradar.exe': [1, 2, 3, 4],
        'DocRadar_Portable_Win64/web_client/version.json': utf8.encode(
          jsonEncode({
            'app_name': 'docradar',
            'version': '99.1.0',
            'build_number': '99',
          }),
        ),
      });
      File(p.join(folder.path, 'DocRadar_Portable_Win64.zip'))
          .writeAsBytesSync(validZip);

      final found = await svc.checkSources(
        localFolder: Directory('"${folder.path}"'),
        includeMirror: false,
        includeGitHub: false,
      );
      expect(found.status, UpdateCheckStatus.updateAvailable);
      expect(found.hasUpdate, isTrue);
      expect(found.candidate!.hasManifest, isFalse);
      expect(found.candidate!.version, '99.1.0');
      expect(found.candidate!.buildNumber, 99);
      expect(
        found.candidate!.spec.sha256,
        sha256.convert(validZip).toString(),
      );

      // Replace with current version -> upToDate.
      File(p.join(folder.path, 'DocRadar_Portable_Win64.zip')).writeAsBytesSync(
        _zipBytes({
          'docradar.exe': [1, 2, 3],
          'web_client/version.json': utf8.encode(
            jsonEncode({
              'app_name': 'docradar',
              'version': appVersionName,
              'build_number': '$appVersionCode',
            }),
          ),
        }),
      );
      final upToDate = await svc.checkSources(
        localFolder: folder,
        includeMirror: false,
        includeGitHub: false,
      );
      expect(upToDate.status, UpdateCheckStatus.upToDate);

      // Direct inspectPackageFile allows same-version reinstall.
      final reinstall = await svc.inspectPackageFile(
        File(p.join(folder.path, 'DocRadar_Portable_Win64.zip')),
        allowSameOrOlder: true,
      );
      expect(reinstall.status, UpdateCheckStatus.updateAvailable);
      expect(reinstall.candidate!.hasManifest, isFalse);
    });

    test('Android manifest-free folder inspects APK, rejects foreign package, and reports upToDate', () async {
      final root = Directory.systemTemp.createTempSync('docradar_direct_apk_');
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final folder = Directory(p.join(root.path, 'updates'))..createSync();
      final apkBytes = _zipBytes({
        'AndroidManifest.xml': [1, 2, 3],
        'classes.dex': [4, 5, 6],
      });
      File(p.join(folder.path, 'DocRadar-android-release-universal.apk'))
          .writeAsBytesSync(apkBytes);

      ApkPackageInfo fakeInfo = const ApkPackageInfo(
        packageName: 'com.other.app',
        appPackageName: 'ru.docradar.docradar',
        versionName: '99.0.0',
        versionCode: 99,
      );
      final svc = UpdateService(
        platformKeyOverride: 'android',
        apkInspector: (_) async => fakeInfo,
      );

      final foreign = await svc.checkFolder(folder, allowDirectPackage: true);
      expect(foreign.hasUpdate, isFalse);
      expect(foreign.message, contains('com.other.app'));

      fakeInfo = const ApkPackageInfo(
        packageName: 'ru.docradar.docradar',
        appPackageName: 'ru.docradar.docradar',
        versionName: '99.2.0',
        versionCode: 99,
      );
      final newer = await svc.checkFolder(folder, allowDirectPackage: true);
      expect(newer.status, UpdateCheckStatus.updateAvailable);
      expect(newer.candidate!.hasManifest, isFalse);
      expect(newer.candidate!.version, '99.2.0');
      expect(newer.candidate!.buildNumber, 99);

      fakeInfo = const ApkPackageInfo(
        packageName: 'ru.docradar.docradar',
        appPackageName: 'ru.docradar.docradar',
        versionName: appVersionName,
        versionCode: appVersionCode,
      );
      final same = await svc.checkFolder(folder, allowDirectPackage: true);
      expect(same.status, UpdateCheckStatus.upToDate);
    });

    test(
      'Windows updater script handles wrapped root folder ZIP while preserving all user data',
      () async {
        final root = Directory.systemTemp.createTempSync(
          'docradar_ps_wrapped_',
        );
        addTearDown(() {
          try {
            root.deleteSync(recursive: true);
          } catch (_) {}
        });
        final targetDir = Directory(p.join(root.path, 'app'))
          ..createSync(recursive: true);
        final stageDir = Directory(p.join(root.path, 'staged'))
          ..createSync(recursive: true);

        void writeText(Directory base, String rel, String content) {
          final f = File(p.join(base.path, rel));
          f.parent.createSync(recursive: true);
          f.writeAsStringSync(content);
        }

        writeText(targetDir, 'docradar.exe', 'EXE_V1');
        writeText(targetDir, 'portable.mode', 'KEEP_PORTABLE');
        writeText(targetDir, 'data/vault/docradar.db', 'KEEP_DB');
        writeText(targetDir, 'data/config.json', 'KEEP_CFG');
        writeText(targetDir, 'data/secrets.enc', 'KEEP_SEC');

        final zipFile = File(p.join(stageDir.path, 'wrapped.zip'))
          ..writeAsBytesSync(
            _zipBytes({
              'DocRadar_Portable_Win64/docradar.exe': utf8.encode('EXE_V2'),
              'DocRadar_Portable_Win64/data/flutter_assets/app.so': utf8.encode(
                'APP_V2',
              ),
              'DocRadar_Portable_Win64/data/vault/docradar.db': utf8.encode(
                'OVERWRITE_ATTEMPT',
              ),
              'DocRadar_Portable_Win64/data/config.json': utf8.encode(
                'OVERWRITE_CFG',
              ),
              'DocRadar_Portable_Win64/portable.mode': utf8.encode(
                'OVERWRITE_MARKER',
              ),
            }),
          );
        final logFile = File(p.join(stageDir.path, 'update_log.txt'));

        final result = await Process.run(
          'powershell.exe',
          [
            '-NoProfile',
            '-NonInteractive',
            '-ExecutionPolicy',
            'Bypass',
            '-EncodedCommand',
            UpdateService.windowsUpdaterEncodedCommand,
          ],
          environment: {
            'DOCRADAR_UPDATE_PID': '999999',
            'DOCRADAR_UPDATE_ZIP': zipFile.path,
            'DOCRADAR_UPDATE_TARGET': targetDir.path,
            'DOCRADAR_UPDATE_EXE': p.join(targetDir.path, 'docradar.exe'),
            'DOCRADAR_UPDATE_LOG': logFile.path,
            'DOCRADAR_UPDATE_PORTABLE': '1',
            'DOCRADAR_UPDATE_NO_LAUNCH': '1',
          },
        );
        expect(
          result.exitCode,
          0,
          reason:
              'stderr: ${result.stderr}\nlog: ${logFile.existsSync() ? logFile.readAsStringSync() : ''}',
        );
        expect(
          File(p.join(targetDir.path, 'docradar.exe')).readAsStringSync(),
          'EXE_V2',
        );
        expect(
          File(
            p.join(targetDir.path, 'data/flutter_assets/app.so'),
          ).readAsStringSync(),
          'APP_V2',
        );
        expect(
          Directory(p.join(targetDir.path, 'DocRadar_Portable_Win64'))
              .existsSync(),
          isFalse,
        );
        expect(
          File(p.join(targetDir.path, 'portable.mode')).readAsStringSync(),
          'KEEP_PORTABLE',
        );
        expect(
          File(
            p.join(targetDir.path, 'data/vault/docradar.db'),
          ).readAsStringSync(),
          'KEEP_DB',
        );
        expect(
          File(p.join(targetDir.path, 'data/config.json')).readAsStringSync(),
          'KEEP_CFG',
        );
        expect(
          File(p.join(targetDir.path, 'data/secrets.enc')).readAsStringSync(),
          'KEEP_SEC',
        );
      },
      skip: !Platform.isWindows,
      timeout: const Timeout(Duration(seconds: 90)),
    );

    test('autoUpdateAutoInstall does not silently install manifest-free packages', () async {
      final root = Directory.systemTemp.createTempSync('docradar_no_auto_');
      final folder = Directory(p.join(root.path, 'updates'))..createSync();
      File(p.join(folder.path, 'DocRadar_Portable_Win64.zip')).writeAsBytesSync(
        _zipBytes({
          'docradar.exe': [1, 2, 3],
          'web_client/version.json': utf8.encode(
            jsonEncode({
              'app_name': 'docradar',
              'version': '99.5.0',
              'build_number': '99',
            }),
          ),
        }),
      );
      var installerRan = false;
      final svc = UpdateService(
        platformKeyOverride: 'windows',
        windowsUpdater: (_, _, _) async {
          installerRan = true;
          return true;
        },
        exitApp: (_) {},
      );
      final controller = AppController(
        rootDirOverride: root,
        secureStore: MemoryKeyStore(),
        kdfParams: KdfParams.fast,
        useLocalAuth: false,
        updateService: svc,
      );
      addTearDown(() async {
        try {
          if (controller.isUnlocked) await controller.lock();
        } catch (_) {}
        controller.dispose();
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      await controller.init();
      await controller.updateSettings((s) {
        s.autoUpdateEnabled = false;
        s.autoUpdateOnlineEnabled = false;
        s.autoUpdateAutoInstall = true;
        s.autoUpdateFolder = folder.path;
      });
      await controller.createVault('Correct-Horse-9');
      controller.acknowledgeRecoveryKey();
      final res = await controller.checkForUpdates(silent: true);
      expect(res.hasUpdate, isTrue);
      expect(res.candidate!.hasManifest, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(installerRan, isFalse);
    });
  });
}
