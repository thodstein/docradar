import 'dart:convert';
import 'dart:io';

import 'package:docradar/services/release_service.dart';
import 'package:docradar/services/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Live network integration check for the update pipeline. Skipped in normal
/// CI runs (no network dependency); run explicitly with:
///
///   $env:DOCRADAR_LIVE_TESTS = "1"
///   flutter test test/unit/live_update_integration_test.dart
///
/// It verifies real GitHub API access, real `docradar_update.json` resolution,
/// real package download + SHA-256 verification and the mirror fallback path
/// over a real loopback HTTP server. Nothing here is needed at runtime.
void main() {
  final live = Platform.environment['DOCRADAR_LIVE_TESTS'] == '1';

  test(
    'live: GitHub Releases primary + mirror update check with real package',
    () async {
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      final tmp = Directory.systemTemp.createTempSync('docradar_live_update_');
      addTearDown(() {
        HttpOverrides.global = prev;
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final releaseService = ReleaseService();
      final fetch = await releaseService.fetchReleases();
      expect(fetch.ok, isTrue, reason: fetch.error ?? 'GitHub fetch failed');
      final snapshot = fetch.snapshot!;
      expect(snapshot.releases, isNotEmpty);
      expect(snapshot.latestManifest, isNotNull);
      final manifest = snapshot.latestManifest!;
      final spec = manifest.files['windows'];
      expect(spec, isNotNull, reason: 'windows package expected in manifest');
      final release = snapshot.latestManifestRelease;
      expect(release, isNotNull);
      final manifestAsset = release!.manifestAsset;
      expect(manifestAsset, isNotNull);
      final packageAsset = release.assetNamed(spec!.fileName);
      expect(packageAsset, isNotNull);
      final manifestAssetSafe = manifestAsset!;
      final packageAssetSafe = packageAsset!;

      final svc = UpdateService(
        platformKeyOverride: 'windows',
        releaseService: releaseService,
      );

      // 1. Primary direction: real GitHub Releases manifest + real package.
      final check = await svc.checkSources(
        localFolder: Directory(p.join(tmp.path, 'no_local_updates')),
        includeLocal: false,
        includeMirror: false,
        includeGitHub: true,
        downloadDir: Directory(p.join(tmp.path, 'github_downloads')),
      );
      expect(
        check.status == UpdateCheckStatus.upToDate ||
            check.status == UpdateCheckStatus.updateAvailable,
        isTrue,
        reason: check.message,
      );
      expect(check.source, 'github');

      final assetDir = Directory(p.join(tmp.path, 'release_assets'));
      final manifestRes = await svc.downloadReleaseAsset(
        release: release,
        asset: manifestAssetSafe,
        targetDir: assetDir,
      );
      expect(manifestRes.ok, isTrue, reason: manifestRes.message);
      expect(manifestRes.manifest?.version, manifest.version);

      final packageRes = await svc.downloadReleaseAsset(
        release: release,
        asset: packageAssetSafe,
        targetDir: assetDir,
        expectedSha256: spec.sha256,
        expectedSize: spec.sizeBytes,
      );
      expect(packageRes.ok, isTrue, reason: packageRes.message);
      final packageFile = packageRes.file!;
      expect(packageFile.existsSync(), isTrue);
      expect(packageFile.lengthSync(), spec.sizeBytes);
      final actualSha = await sha256OfFile(packageFile);
      expect(actualSha, spec.sha256);

      // 2. Mirror direction: real loopback HTTP server serving the downloaded
      //    package + a mirrored manifest with a newer version number.
      final mirror = Directory(p.join(tmp.path, 'mirror'))..createSync();
      final mirroredZip = File(p.join(mirror.path, spec.fileName));
      await packageFile.copy(mirroredZip.path);
      final bumped = UpdateManifest(
        version: '99.0.0',
        buildNumber: 990,
        releasedAt: DateTime.now().toUtc(),
        notes: 'Live mirror check',
        files: {
          ...manifest.files,
          'windows': UpdateFileSpec(
            fileName: spec.fileName,
            sha256: spec.sha256,
            sizeBytes: spec.sizeBytes,
          ),
        },
      );
      final mirrorManifestBytes = utf8.encode(jsonEncode(bumped.toJson()));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((req) async {
        if (req.uri.path == '/mirror/docradar_update.json') {
          req.response.headers.contentType = ContentType.json;
          req.response.add(mirrorManifestBytes);
        } else if (req.uri.path == '/mirror/${spec.fileName}') {
          final bytes = mirroredZip.readAsBytesSync();
          req.response.headers.contentLength = bytes.length;
          req.response.add(bytes);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final mirrorRes = await svc.checkSources(
        localFolder: Directory(p.join(tmp.path, 'no_local_updates')),
        mirrorSource: 'http://127.0.0.1:${server.port}/mirror/',
        includeLocal: true,
        includeMirror: true,
        includeGitHub: false,
        downloadDir: Directory(p.join(tmp.path, 'mirror_downloads')),
      );
      expect(mirrorRes.status, UpdateCheckStatus.updateAvailable);
      expect(mirrorRes.source, 'mirror');
      expect(mirrorRes.candidate!.version, '99.0.0');
      expect(mirrorRes.candidate!.file.lengthSync(), spec.sizeBytes);
      expect(await sha256OfFile(mirrorRes.candidate!.file), spec.sha256);
    },
    skip: !live,
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
