import 'dart:convert';
import 'dart:io';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/secure_key_store.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/platform/app_paths_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/widget_harness.dart';

void main() {
  group('W1 AppPathsResolver', () {
    test('portable.mode redirects every path into ./data next to exe', () {
      final exeDir = p.join('C:\\Portable', 'DocRadar');
      final exe = p.join(exeDir, 'docradar.exe');
      final r = AppPathsResolver.resolve(
        executablePath: exe,
        args: const [],
        standardSupportDir: Directory(
          p.join('C:\\Users', 'user', 'AppData', 'Roaming'),
        ),
        markerExists: true,
      );
      expect(r.portable, isTrue);
      final data = p.join(exeDir, 'data');
      expect(r.dataDir.path, data);
      expect(r.vaultDir.path, p.join(data, 'vault'));
      expect(r.blobsDir.path, p.join(data, 'vault', 'blobs'));
      expect(r.logsDir.path, p.join(data, 'logs'));
      expect(r.tempDir.path, p.join(data, 'tmp'));
      expect(r.configFile.path, p.join(data, 'config.json'));
      for (final path in [
        r.dataDir.path,
        r.vaultDir.path,
        r.blobsDir.path,
        r.logsDir.path,
        r.tempDir.path,
        r.configFile.path,
      ]) {
        expect(path == data || p.isWithin(data, path), isTrue, reason: path);
        expect(path.toLowerCase(), isNot(contains('appdata')));
        expect(path.toLowerCase(), isNot(contains('localappdata')));
      }
    });

    test(
      '--portable flag works without marker; standard mode keeps support dir',
      () {
        final exeDir = Directory.systemTemp.createTempSync('docradar_paths_');
        addTearDown(() {
          try {
            if (exeDir.existsSync()) exeDir.deleteSync(recursive: true);
          } catch (_) {}
        });
        final exe = p.join(exeDir.path, 'docradar.exe');
        final flag = AppPathsResolver.resolve(
          executablePath: exe,
          args: const ['--portable'],
          standardSupportDir: Directory(p.join(exeDir.path, 'support')),
        );
        expect(flag.portable, isTrue);
        expect(flag.dataDir.path, p.join(exeDir.path, 'data'));

        final standard = AppPathsResolver.resolve(
          executablePath: exe,
          args: const [],
          standardSupportDir: Directory(p.join(exeDir.path, 'support')),
          markerExists: false,
        );
        expect(standard.portable, isFalse);
        expect(
          standard.dataDir.path,
          p.join(exeDir.path, 'support', 'DocRadar'),
        );
        expect(
          standard.configFile.path,
          p.join(standard.dataDir.path, 'settings.json'),
        );
        expect(standard.vaultDir.path, p.join(standard.dataDir.path, 'vault'));
      },
    );

    test('PortableSecureKeyStore encrypts secrets inside data dir', () async {
      final dir = Directory.systemTemp.createTempSync(
        'docradar_portable_store_',
      );
      addTearDown(() {
        try {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final store = PortableSecureKeyStore(
        file: File(p.join(dir.path, 'secrets.enc')),
        keyFile: File(p.join(dir.path, '.secrets.key')),
      );
      await store.write('token', 'super-secret-value');
      expect(await store.read('token'), 'super-secret-value');
      final raw = File(p.join(dir.path, 'secrets.enc'))
          .readAsStringSync(encoding: latin1);
      expect(raw, isNot(contains('super-secret-value')));
      final reopened = PortableSecureKeyStore(
        file: File(p.join(dir.path, 'secrets.enc')),
        keyFile: File(p.join(dir.path, '.secrets.key')),
      );
      expect(await reopened.read('token'), 'super-secret-value');
      await reopened.delete('token');
      expect(await reopened.read('token'), isNull);
      // Concurrent writes are serialized and never rotate the key file.
      final fresh = PortableSecureKeyStore(
        file: File(p.join(dir.path, 'secrets2.enc')),
        keyFile: File(p.join(dir.path, '.secrets2.key')),
      );
      await Future.wait([
        fresh.write('a', 'one'),
        fresh.write('b', 'two'),
        fresh.write('c', 'three'),
      ]);
      expect(await fresh.read('a'), 'one');
      expect(await fresh.read('b'), 'two');
      expect(await fresh.read('c'), 'three');
    });

    test('CliArgs parses flags and key=value pairs', () {
      final cli = CliArgs.parse([
        '--setup-web-tunnel',
        '--mode=quick',
        '--token=abc=def',
        '--portable',
      ]);
      expect(cli.has('setup-web-tunnel'), isTrue);
      expect(cli.has('portable'), isTrue);
      expect(cli['mode'], 'quick');
      expect(cli['token'], 'abc=def');
      expect(cli['missing'], isNull);
    });

    test('portable AppController keeps config and vault inside data', () async {
      final exeDir = Directory.systemTemp.createTempSync(
        'docradar_portable_ctrl_',
      );
      addTearDown(() {
        try {
          if (exeDir.existsSync()) exeDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      File(p.join(exeDir.path, 'portable.mode')).writeAsStringSync('');
      final resolver = AppPathsResolver.resolve(
        executablePath: p.join(exeDir.path, 'docradar.exe'),
        markerExists: true,
      );
      final c = AppController(
        pathsResolver: resolver,
        secureStore: MemoryKeyStore(),
        kdfParams: KdfParams.fast,
        useLocalAuth: false,
      );
      addTearDown(() async {
        try {
          await c.lock();
        } catch (_) {}
        c.dispose();
      });
      await c.init();
      await c.createVault('Correct-Horse-9');
      c.acknowledgeRecoveryKey();
      expect(c.isPortable, isTrue);
      expect(c.settingsFile.path, p.join(resolver.dataDir.path, 'config.json'));
      expect(c.settingsFile.existsSync(), isTrue);
      expect(p.isWithin(resolver.dataDir.path, c.vaultDir.path), isTrue);
      expect(c.vault.metaFile.existsSync(), isTrue);
      expect(p.isWithin(resolver.dataDir.path, c.vault.metaFile.path), isTrue);
      expect(c.vault.dbFile.existsSync(), isTrue);
      expect(p.isWithin(resolver.dataDir.path, c.vault.dbFile.path), isTrue);
      // Only the marker and data/ exist next to the executable.
      final entries = exeDir.listSync().map((e) => p.basename(e.path)).toSet();
      expect(entries, containsAll(['portable.mode', 'data']));
      expect(entries.length, 2);
    });
  });
}
