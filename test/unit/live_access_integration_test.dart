import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/app/web_vault_backend.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/tunnel/cloudflared_downloader.dart';
import 'package:docradar/core/tunnel/tunnel_manager.dart';
import 'package:docradar/core/tunnel/tunnel_state.dart';
import 'package:docradar/core/web_server/web_access_server.dart';
import 'package:docradar/core/web_server/web_auth_middleware.dart';
import 'package:docradar/core/webauth/web_crypto.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/services/backup_service.dart';
import 'package:docradar/services/sync/sync_folder_transport.dart';
import 'package:docradar/services/sync/sync_remote_store.dart';
import 'package:docradar/web/web_api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'dart:convert';

import '../support/repo_harness.dart';
import '../support/widget_harness.dart';

/// Live practical checks for optional network integrations. Skipped in normal
/// CI runs; run explicitly with:
///
///   $env:DOCRADAR_LIVE_TESTS = "1"
///   $env:DOCRADAR_WEBDAV_URL = "http://127.0.0.1:8088/"
///   $env:DOCRADAR_WEBDAV_USER = "test"
///   $env:DOCRADAR_WEBDAV_PASS = "testpass"
///   $env:DOCRADAR_TAILSCALE_PATH = "C:\Program Files\Tailscale\tailscale.exe"
///   flutter test test/unit/live_access_integration_test.dart
Future<String?> _findExecutable(List<String> candidates) async {
  for (final candidate in candidates) {
    if (candidate.isEmpty) continue;
    try {
      final f = File(candidate);
      if (f.existsSync()) return f.path;
    } catch (_) {}
    try {
      final which = Platform.isWindows ? 'where' : 'which';
      final res = await Process.run(which, [candidate]);
      if (res.exitCode == 0) {
        final first = (res.stdout as String)
            .split(RegExp(r'[\r\n]+'))
            .map((e) => e.trim())
            .firstWhere((e) => e.isNotEmpty, orElse: () => '');
        if (first.isNotEmpty && File(first).existsSync()) return first;
      }
    } catch (_) {}
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final live = Platform.environment['DOCRADAR_LIVE_TESTS'] == '1';
  final davUrl = (Platform.environment['DOCRADAR_WEBDAV_URL'] ?? '').trim();
  final davUser = (Platform.environment['DOCRADAR_WEBDAV_USER'] ?? 'test')
      .trim();
  final davPass = Platform.environment['DOCRADAR_WEBDAV_PASS'] ?? 'testpass';

  test(
    'live: real WebDAV backup upload/list/download and encrypted sync',
    () async {
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      final tmp = Directory.systemTemp.createTempSync('docradar_live_dav_');
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final a = await openTestRepo(
        name: 'live_dav_a_$stamp',
        deviceId: 'device-live-a',
      );
      final b = await openTestRepo(
        name: 'live_dav_b_$stamp',
        deviceId: 'device-live-b',
        dek: a.dek,
      );
      addTearDown(() async {
        HttpOverrides.global = prev;
        await a.dispose();
        await b.dispose();
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final backupService = BackupService(crypto: DefaultCryptoService());
      final ok = await backupService.testWebDav(
        url: davUrl,
        user: davUser,
        password: davPass,
      );
      expect(ok, isTrue, reason: 'WebDAV ping failed');

      final backup = File(p.join(tmp.path, 'live_$stamp.drbackup'))
        ..writeAsBytesSync(
          Uint8List.fromList(List<int>.generate(4096, (i) => (i * 13) & 0xff)),
        );
      const folder = 'docradar-live-backups';
      await backupService.uploadWebDav(
        backup: backup,
        url: davUrl,
        user: davUser,
        password: davPass,
        folder: folder,
        retention: 5,
      );
      final listed = await backupService.listWebDav(
        url: davUrl,
        user: davUser,
        password: davPass,
        folder: folder,
      );
      expect(listed.map((e) => e.name), contains(p.basename(backup.path)));
      final downloaded = await backupService.downloadWebDav(
        name: p.basename(backup.path),
        url: davUrl,
        user: davUser,
        password: davPass,
        folder: folder,
        targetDir: Directory(p.join(tmp.path, 'downloaded')),
      );
      expect(downloaded.readAsBytesSync(), backup.readAsBytesSync());

      // Real encrypted delta/blob sync through WebDavSyncStore.
      final syncFolder = 'docradar-live-sync-$stamp';
      final vaultId = 'vault-live-dav';
      final syncKey = DefaultCryptoService().hkdf(a.dek, 'sync');
      final kcv = DefaultCryptoService().computeKcv(a.dek);
      WebDavSyncStore store() => WebDavSyncStore(
        url: davUrl,
        user: davUser,
        password: davPass,
        folder: syncFolder,
      );
      SyncFolderTransport transport(TestRepo r, String name) =>
          SyncFolderTransport(
            repo: r.repo,
            syncKey: syncKey,
            vaultId: vaultId,
            vaultKcv: kcv,
            deviceName: name,
          );
      final doc = await a.repo.createDocument(
        DocumentDraft(title: 'Live WebDAV secret title'),
      );
      final payload = Uint8List.fromList(
        List<int>.generate(3000, (i) => (i * 7 + 3) & 0xff),
      );
      final att = await a.repo.addAttachmentBytes(
        doc.id,
        payload,
        filename: 'live-dav.bin',
      );
      final blobUuid = att.attachment!.blobUuid;
      final resA = await transport(
        a,
        'A',
      ).syncStore(store(), downloadPolicy: 'full');
      expect(resA.blobsUploaded, 1);
      expect(resA.blobsFailed, 0);
      final resB = await transport(
        b,
        'B',
      ).syncStore(store(), downloadPolicy: 'full');
      expect(resB.blobsDownloaded, 1);
      expect(resB.blobsFailed, 0);
      final views = await b.repo.loadAllViews();
      expect(views.map((v) => v.title), contains('Live WebDAV secret title'));
      expect(await b.blobs.decryptBytes(blobUuid, b.dek), payload);
    },
    skip: !live || davUrl.isEmpty,
    timeout: const Timeout(Duration(minutes: 4)),
  );

  test(
    'live: CloudflaredDownloader downloads and SHA-256-verifies official binary',
    () async {
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      final tmp = Directory.systemTemp.createTempSync(
        'docradar_live_cloudflared_',
      );
      addTearDown(() {
        HttpOverrides.global = prev;
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final downloader = CloudflaredDownloader();
      final stages = <String>[];
      final file = await downloader.ensureBinary(
        appDir: tmp,
        onProgress: (stage, progress) => stages.add(stage),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1024 * 1024));
      expect(stages, contains('done'));
      final version = await Process.run(file.path, ['--version']);
      expect(version.exitCode, 0);
      expect(
        '${version.stdout}${version.stderr}'.toLowerCase(),
        contains('cloudflared'),
      );
      // Second call reuses the verified binary (no re-download).
      final again = await downloader.ensureBinary(appDir: tmp);
      expect(again.path, file.path);
    },
    skip: !live,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'live: cloudflared Quick Tunnel publishes local health endpoint over HTTPS',
    () async {
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      final cloudflared = await _findExecutable([
        (Platform.environment['DOCRADAR_CLOUDFLARED_PATH'] ?? '').trim(),
        if (Platform.isWindows)
          r'C:\Program Files (x86)\cloudflared\cloudflared.exe',
        if (Platform.isWindows) r'C:\Program Files\cloudflared\cloudflared.exe',
        'cloudflared',
      ]);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        if (req.uri.path == '/api/v1/health') {
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"status":"ok","service":"docradar-live-test"}');
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });
      addTearDown(() async {
        await server.close(force: true);
      });
      if (cloudflared == null) {
        HttpOverrides.global = prev;
        return;
      }
      final manager = TunnelManager(
        localPort: server.port,
        cloudflaredPath: cloudflared,
        preferredProtocol: 'http2',
        healthTimeout: const Duration(seconds: 90),
      );
      addTearDown(() async {
        await manager.dispose();
        HttpOverrides.global = prev;
      });
      final state = await manager.start(mode: TunnelMode.quick);
      expect(
        state.status,
        TunnelStatus.online,
        reason: 'cloudflared quick tunnel failed: ${state.message}',
      );
      expect(state.publicUrl, isNotNull);
      expect(Uri.parse(state.publicUrl!).host, endsWith('.trycloudflare.com'));
      expect(manager.isRunning, isTrue);
      await manager.stop();
      expect(manager.isRunning, isFalse);
      expect(manager.state.status, TunnelStatus.offline);
    },
    skip: !live,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'live: Quick Tunnel serves compiled Web client + starter pack Zero-Knowledge API',
    () async {
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      final cloudflared = await _findExecutable([
        (Platform.environment['DOCRADAR_CLOUDFLARED_PATH'] ?? '').trim(),
        if (Platform.isWindows)
          r'C:\Program Files (x86)\cloudflared\cloudflared.exe',
        if (Platform.isWindows) r'C:\Program Files\cloudflared\cloudflared.exe',
        'cloudflared',
      ]);
      if (cloudflared == null) {
        HttpOverrides.global = prev;
        return;
      }
      final webDir = Directory(p.join(Directory.current.path, 'build', 'web'));
      expect(
        File(p.join(webDir.path, 'index.html')).existsSync(),
        isTrue,
        reason: 'Run flutter build web --release --no-web-resources-cdn first',
      );
      final root = Directory.systemTemp.createTempSync('docradar_live_full_web_');
      final controller = newTestController(root);
      await controller.init();
      final started = await controller.quickStartVault(autoStartWebAccess: false);
      expect(
        started,
        isTrue,
        reason: 'quickStartVault failed: ${controller.errorMessage}',
      );
      final pin = controller.ensureWebPin();
      final auth = WebAuthService(db: controller.repo.db, pinProvider: () => pin);
      final backend = WebVaultBackend(
        repo: controller.repo,
        vault: controller.vault,
        deviceName: controller.device.name,
        schemaVersion: 5,
      );
      final server = WebAccessServer(
        webClientDir: webDir,
        auth: auth,
        backend: backend,
        port: 0,
        version: '1.4.7',
      );
      await server.start();
      final manager = TunnelManager(
        localPort: server.actualPort,
        cloudflaredPath: cloudflared,
        preferredProtocol: 'http2',
        healthTimeout: const Duration(seconds: 45),
      );
      addTearDown(() async {
        await manager.dispose();
        await server.stop();
        if (controller.isUnlocked) await controller.lock();
        controller.dispose();
        HttpOverrides.global = prev;
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });

      final state = await manager.start(mode: TunnelMode.quick);
      expect(
        state.status,
        TunnelStatus.online,
        reason: 'Quick Tunnel failed: ${state.message}',
      );
      final pub = state.publicUrl!;

      // Verify local server SPA + security headers directly.
      final localClient = HttpClient();
      try {
        final req = await localClient.getUrl(Uri.parse('${server.localUrl}/'));
        final resp = await req.close();
        final html = await utf8.decoder.bind(resp).join();
        expect(resp.statusCode, 200);
        expect(html, contains('DocRadar Web'));
        expect(html, contains('flutter_bootstrap.js'));
        expect(resp.headers.value('cache-control'), contains('no-store'));
        expect(resp.headers.value('x-frame-options'), 'DENY');
        expect(resp.headers.value('x-content-type-options'), 'nosniff');
        expect(resp.headers.value('content-security-policy'), isNotNull);
      } finally {
        localClient.close(force: true);
      }

      // Verify Zero-Knowledge login + encrypted /vault payload against backend.
      final api = WebApiClient(
        dio: Dio(
          BaseOptions(
            baseUrl: server.localUrl,
            validateStatus: (s) => s != null && s < 500,
          ),
        ),
      );
      final health = await api.health();
      expect(health['status'], 'ok');
      expect(health['vault_ready'], isTrue);
      final meta = await api.prepare(pin);
      final pw = await controller.secureStore.read('docradar.quickstart.password');
      final dek = await WebApiClient.unlockDek(masterPassword: pw!, meta: meta);
      final token = await api.login(pin);
      final webKey = WebCrypto.webApiKeyFromDek(dek);
      final vaultData =
          (await api.getEncrypted('/api/v1/vault', webKey, token) as Map)
              .cast<String, dynamic>();
      expect((vaultData['documents'] as List).length, greaterThanOrEqualTo(9));
      expect((vaultData['smart_folders'] as List).length, 5);
      expect(vaultData['upcoming_costs'], isA<Map>());
      expect(pub, startsWith('https://'));
      await api.logout(token);
    },
    skip: !live,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'live: Tailscale binary + TunnelManager funnel start/stop is safe',
    () async {
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      final tailscale = await _findExecutable([
        (Platform.environment['DOCRADAR_TAILSCALE_PATH'] ?? '').trim(),
        if (Platform.isWindows) r'C:\Program Files\Tailscale\tailscale.exe',
        'tailscale',
      ]);
      if (tailscale == null) {
        HttpOverrides.global = prev;
        return;
      }
      try {
        final version = await Process.run(tailscale, ['version']);
        expect(version.exitCode, 0, reason: '${version.stderr}');
        expect((version.stdout as String).toLowerCase(), contains('tailscale'));

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((req) async {
          if (req.uri.path == '/api/v1/health') {
            req.response.headers.contentType = ContentType.json;
            req.response.write('{"status":"ok"}');
          } else {
            req.response.statusCode = 404;
          }
          await req.response.close();
        });
        final manager = TunnelManager(
          localPort: server.port,
          cloudflaredPath: 'cloudflared',
          tailscalePath: tailscale,
          healthTimeout: const Duration(seconds: 25),
        );
        try {
          final state = await manager.start(mode: TunnelMode.tailscale);
          // Either online (machine is logged in to a tailnet and Funnel is
          // allowed) or an explicit error (logged out / Funnel not enabled).
          // Both must terminate cleanly without leaving a process/state stuck.
          if (state.status == TunnelStatus.online) {
            expect(state.publicUrl, isNotNull);
            expect(Uri.parse(state.publicUrl!).host, endsWith('.ts.net'));
            await manager.stop();
          } else {
            expect(state.status, TunnelStatus.error);
            expect(state.message, isNotNull);
            await manager.stop();
          }
          expect(manager.isRunning, isFalse);
        } finally {
          await manager.dispose();
          await server.close(force: true);
        }
      } finally {
        HttpOverrides.global = prev;
      }
    },
    skip: !live,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  final demoPort = int.tryParse(
    (Platform.environment['DOCRADAR_DEMO_SERVER_PORT'] ?? '').trim(),
  );
  test(
    'live demo: serve compiled Web client with Starter Pack until killed',
    () async {
      final tmp = Directory.systemTemp.createTempSync('docradar_web_demo_');
      final controller = AppController(
        rootDirOverride: tmp,
        secureStore: MemoryKeyStore(),
        kdfParams: KdfParams.fast,
        useLocalAuth: false,
      );
      await controller.init();
      await controller.updateSettings((s) {
        s.autoUpdateEnabled = false;
        s.autoUpdateOnlineEnabled = false;
        s.webAccessPin = '123456';
      });
      final ok = await controller.quickStartVault(autoStartWebAccess: false);
      expect(ok, isTrue);
      final pass = await controller.secureStore.read(
        'docradar.quickstart.password',
      );
      expect(pass, isNotNull);
      final webDir = Directory('build/web');
      expect(File(p.join(webDir.path, 'index.html')).existsSync(), isTrue);

      final auth = WebAuthService(
        db: controller.repo.db,
        pinProvider: () => '123456',
        idleTimeoutMinutes: () => 30,
      );
      final backend = WebVaultBackend(
        repo: controller.repo,
        vault: controller.vault,
        deviceName: 'DocRadar Demo PC',
        schemaVersion: 5,
        idleTimeoutMinutes: () => 30,
        isVisible: controller.isViewAccessible,
        isWorkspaceAccessible: controller.isWorkspaceAccessible,
      );
      final server = WebAccessServer(
        webClientDir: webDir,
        auth: auth,
        backend: backend,
        port: demoPort!,
        version: '1.4.7',
      );
      await server.start();
      stdout.writeln(
        'DEMO_READY url=${server.localUrl} pin=123456 pass=$pass',
      );
      addTearDown(() async {
        await server.stop();
        await controller.lock();
        await controller.db?.close();
        controller.dispose();
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      await Completer<void>().future;
    },
    skip: demoPort == null || demoPort <= 0,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
