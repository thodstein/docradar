import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:docradar/app/app_controller.dart';
import 'package:docradar/core/app_version.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/services/release_service.dart';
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
  'released_at': '2026-12-24T10:00:00Z',
  'notes': notes,
  'files': files,
});

Map<String, dynamic> _releaseJson({
  required String tag,
  required String name,
  required List<Map<String, dynamic>> assets,
  bool prerelease = true,
  String? publishedAt,
}) => {
  'id': tag.hashCode & 0x7fffffff,
  'tag_name': tag,
  'name': name,
  'body': 'Описание релиза $name',
  'prerelease': prerelease,
  'draft': false,
  'published_at': publishedAt ?? '2026-12-24T10:00:00Z',
  'created_at': publishedAt ?? '2026-12-24T10:00:00Z',
  'html_url': 'https://github.com/thodstein/docradar/releases/tag/$tag',
  'assets': assets,
};

Map<String, dynamic> _assetJson(
  String name,
  List<int> bytes, {
  String? tag,
}) => {
  'name': name,
  'size': bytes.length,
  'content_type': 'application/octet-stream',
  'updated_at': '2026-12-24T10:05:00Z',
  'browser_download_url':
      'https://github.com/thodstein/docradar/releases/download/${tag ?? 'auto-latest'}/$name',
};

class _FakeTransport implements UpdateTransport {
  _FakeTransport({required this.fetchHandler, this.downloadHandler});

  final Future<FetchedResource> Function(
    Uri uri,
    Map<String, String> headers,
    int maxBytes,
  )
  fetchHandler;
  final Future<int> Function(
    Uri uri,
    File target,
    int maxBytes,
    int? expectedTotal,
    void Function(int received, int? total)? onProgress,
  )?
  downloadHandler;

  int fetchCalls = 0;
  int downloadCalls = 0;

  @override
  Future<FetchedResource> fetch(
    Uri uri, {
    Map<String, String> headers = const {},
    int maxBytes = 512 * 1024,
    Duration timeout = const Duration(seconds: 15),
  }) {
    fetchCalls++;
    return fetchHandler(uri, headers, maxBytes);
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
  }) {
    downloadCalls++;
    final handler = downloadHandler;
    if (handler == null) {
      throw UpdateHttpException('download not configured');
    }
    return handler(uri, target, maxBytes, expectedTotal, onProgress);
  }
}

FetchedResource _bytesResource(Uri uri, List<int> bytes) => FetchedResource(
  bytes: Uint8List.fromList(bytes),
  uri: uri,
  contentLength: bytes.length,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UpdateUrlPolicy and release parsing', () {
    test('accepts https/loopback http and rejects unsafe URLs', () {
      expect(
        UpdateUrlPolicy.isValidUpdateUrl(
          Uri.parse('https://mirror.example.com/docradar/docradar_update.json'),
        ),
        isTrue,
      );
      expect(
        UpdateUrlPolicy.isValidUpdateUrl(
          Uri.parse('http://127.0.0.1:8080/docradar_update.json'),
        ),
        isTrue,
      );
      expect(
        UpdateUrlPolicy.isValidUpdateUrl(
          Uri.parse('http://localhost:8080/docradar_update.json'),
        ),
        isTrue,
      );
      expect(
        UpdateUrlPolicy.isValidUpdateUrl(
          Uri.parse('http://mirror.example.com/docradar_update.json'),
        ),
        isFalse,
      );
      expect(
        UpdateUrlPolicy.isValidUpdateUrl(
          Uri.parse('https://user:pass@mirror.example.com/x.json'),
        ),
        isFalse,
      );
      expect(
        UpdateUrlPolicy.isValidUpdateUrl(
          Uri.parse('https://mirror.example.com/x.json#frag'),
        ),
        isFalse,
      );
      expect(
        UpdateUrlPolicy.isValidUpdateUrl(Uri.parse('file:///C:/updates')),
        isFalse,
      );
      expect(
        UpdateUrlPolicy.isValidUpdateUrl(Uri.parse('ftp://example.com/x')),
        isFalse,
      );
      const repo = defaultGitHubReleasesRepo;
      expect(
        UpdateUrlPolicy.isValidGitHubReleaseUrl(
          Uri.parse(
            'https://github.com/thodstein/docradar/releases/tag/auto-latest',
          ),
          repo,
        ),
        isTrue,
      );
      expect(
        UpdateUrlPolicy.isValidGitHubReleaseUrl(
          Uri.parse('https://evil.example/thodstein/docradar/releases/tag/x'),
          repo,
        ),
        isFalse,
      );
      expect(
        UpdateUrlPolicy.isValidGitHubAssetUrl(
          Uri.parse(
            'https://github.com/thodstein/docradar/releases/download/auto-latest/docradar_update.json',
          ),
          repo,
          'docradar_update.json',
        ),
        isTrue,
      );
      expect(
        UpdateUrlPolicy.isValidGitHubAssetUrl(
          Uri.parse(
            'https://github.com/thodstein/docradar/releases/download/auto-latest/../evil.json',
          ),
          repo,
          'evil.json',
        ),
        isFalse,
      );
    });

    test(
      'ReleaseInfo rejects unsafe asset/release URLs and trims long text',
      () {
        final release = ReleaseInfo.tryParse(
          _releaseJson(
            tag: 'auto-build-99.0.0-b99',
            name: 'DocRadar 99',
            assets: [
              _assetJson('docradar_update.json', [1, 2, 3], tag: 'auto-latest'),
              {
                'name': '../evil.zip',
                'size': 10,
                'browser_download_url': 'https://github.com/thodstein/docradar/releases/download/auto-latest/evil.zip',
              },
              {
                'name': 'ok.zip',
                'size': 10,
                'browser_download_url': 'https://evil.example/ok.zip',
              },
            ],
          ),
        );
        expect(release, isNotNull);
        expect(release!.tagName, 'auto-build-99.0.0-b99');
        expect(release.assets.length, 1);
        expect(release.assets.first.isManifest, isTrue);
        expect(release.manifestAsset, isNotNull);
        expect(release.effectiveDate, isNotNull);

        expect(
          ReleaseInfo.tryParse({
            ..._releaseJson(tag: 'x', name: 'x', assets: const []),
            'html_url': 'javascript:alert(1)',
          }),
          isNull,
        );
        expect(
          ReleaseInfo.tryParse({
            ..._releaseJson(tag: 'x', name: 'x', assets: const []),
            'tag_name': 'bad\ntag',
          }),
          isNull,
        );
      },
    );
  });

  group('ReleaseService', () {
    test('fetches releases, resolves newest manifest and caches it', () async {
      final zip = _zipBytes({
        'docradar.exe': [1, 2, 3],
      });
      final manifestOld = _manifest(
        version: '99.0.0',
        build: 99,
        files: {'windows': _entry('DocRadar-windows-x64-release.zip', zip)},
      );
      final manifestNew = _manifest(
        version: '99.1.0',
        build: 100,
        files: {'windows': _entry('DocRadar-windows-x64-release.zip', zip)},
        notes: 'Новая версия',
      );
      final transport = _FakeTransport(
        fetchHandler: (uri, headers, maxBytes) async {
          if (uri.host == 'api.github.com') {
            return _bytesResource(
              uri,
              utf8.encode(
                jsonEncode([
                  _releaseJson(
                    tag: 'auto-build-99.1.0-b100',
                    name: 'DocRadar 99.1.0 build 100',
                    publishedAt: '2026-12-24T12:00:00Z',
                    assets: [
                      _assetJson(
                        'docradar_update.json',
                        utf8.encode(manifestNew),
                        tag: 'auto-build-99.1.0-b100',
                      ),
                    ],
                  ),
                  _releaseJson(
                    tag: 'auto-build-99.0.0-b99',
                    name: 'DocRadar 99.0.0 build 99',
                    publishedAt: '2026-12-24T10:00:00Z',
                    assets: [
                      _assetJson(
                        'docradar_update.json',
                        utf8.encode(manifestOld),
                        tag: 'auto-build-99.0.0-b99',
                      ),
                    ],
                  ),
                  {
                    ..._releaseJson(
                      tag: 'draft-release',
                      name: 'Draft',
                      assets: const [],
                    ),
                    'draft': true,
                  },
                  {
                    ..._releaseJson(
                      tag: 'bad-url',
                      name: 'Bad',
                      assets: const [],
                    ),
                    'html_url': 'https://evil.example/releases/tag/bad-url',
                  },
                ]),
              ),
            );
          }
          if (uri.path.endsWith('/docradar_update.json')) {
            final isNew = uri.path.contains('99.1.0');
            return _bytesResource(
              uri,
              utf8.encode(isNew ? manifestNew : manifestOld),
            );
          }
          throw UpdateHttpException('unexpected ${uri.path}', statusCode: 404);
        },
      );
      final svc = ReleaseService(transport: transport);
      final res = await svc.fetchReleases();
      expect(res.ok, isTrue);
      final snap = res.snapshot!;
      expect(snap.releases.length, 2);
      expect(snap.releases.first.tagName, 'auto-build-99.1.0-b100');
      expect(snap.latestManifest?.version, '99.1.0');
      expect(snap.latestManifest?.buildNumber, 100);
      expect(snap.latestManifestTag, 'auto-build-99.1.0-b100');
      expect(snap.latestManifestRelease?.tagName, 'auto-build-99.1.0-b100');

      final tmp = Directory.systemTemp.createTempSync(
        'docradar_release_cache_',
      );
      addTearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final cacheFile = File(p.join(tmp.path, 'releases_cache.json'));
      await svc.saveCache(cacheFile, snap);
      expect(cacheFile.existsSync(), isTrue);
      final loaded = svc.loadCache(cacheFile);
      expect(loaded, isNotNull);
      expect(loaded!.releases.length, 2);
      expect(loaded.latestManifest?.version, '99.1.0');
      expect(loaded.latestManifestTag, 'auto-build-99.1.0-b100');
      expect(loaded.latestManifestRaw, isNotNull);

      // Corrupt cache is ignored.
      cacheFile.writeAsStringSync('{broken');
      expect(svc.loadCache(cacheFile), isNull);
      expect(svc.loadCache(File(p.join(tmp.path, 'missing.json'))), isNull);
    });

    test(
      'reports friendly errors for GitHub rate limits and bad JSON',
      () async {
        final limited = ReleaseService(
          transport: _FakeTransport(
            fetchHandler: (uri, headers, maxBytes) async {
              throw UpdateHttpException(
                'Сервер обновлений ограничил запросы (HTTP 403). Попробуйте позже или укажите зеркало.',
                statusCode: 403,
              );
            },
          ),
        );
        final res = await limited.fetchReleases();
        expect(res.ok, isFalse);
        expect(res.error, contains('HTTP 403'));

        final badJson = ReleaseService(
          transport: _FakeTransport(
            fetchHandler: (uri, headers, maxBytes) async =>
                _bytesResource(uri, utf8.encode('not-json')),
          ),
        );
        final bad = await badJson.fetchReleases();
        expect(bad.ok, isFalse);
        expect(bad.error, contains('некорректный'));
      },
    );
  });

  group('Multi-source UpdateService.checkSources', () {
    late Directory root;
    late Directory emptyLocal;
    late Directory downloads;
    late Uint8List zip;
    late String manifest;
    late List<int> manifestBytes;

    setUp(() {
      root = Directory.systemTemp.createTempSync('docradar_sources_');
      emptyLocal = Directory(p.join(root.path, 'updates'))..createSync();
      downloads = Directory(p.join(root.path, 'downloads'));
      zip = _zipBytes({
        'docradar.exe': [1, 2, 3, 4],
      });
      manifest = _manifest(
        version: '99.0.0',
        build: 99,
        files: {'windows': _entry('DocRadar-windows-x64-release.zip', zip)},
      );
      manifestBytes = utf8.encode(manifest);
    });

    tearDown(() {
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });

    test(
      'GitHub primary downloads and verifies package with progress',
      () async {
        final asset = _assetJson(
          'DocRadar-windows-x64-release.zip',
          zip,
          tag: 'auto-build-99.0.0-b99',
        );
        final transport = _FakeTransport(
          fetchHandler: (uri, headers, maxBytes) async {
            if (uri.host == 'api.github.com') {
              return _bytesResource(
                uri,
                utf8.encode(
                  jsonEncode([
                    _releaseJson(
                      tag: 'auto-build-99.0.0-b99',
                      name: 'DocRadar 99.0.0 build 99',
                      assets: [
                        _assetJson(
                          'docradar_update.json',
                          manifestBytes,
                          tag: 'auto-build-99.0.0-b99',
                        ),
                        asset,
                      ],
                    ),
                  ]),
                ),
              );
            }
            if (uri.path.endsWith('/docradar_update.json')) {
              return _bytesResource(uri, manifestBytes);
            }
            throw UpdateHttpException(
              'unexpected ${uri.path}',
              statusCode: 404,
            );
          },
          downloadHandler:
              (uri, target, maxBytes, expectedTotal, onProgress) async {
                expect(uri.host, 'github.com');
                expect(maxBytes, zip.length);
                target.parent.createSync(recursive: true);
                await target.writeAsBytes(zip, flush: true);
                onProgress?.call(zip.length ~/ 2, zip.length);
                onProgress?.call(zip.length, zip.length);
                return zip.length;
              },
        );
        final svc = UpdateService(
          platformKeyOverride: 'windows',
          releaseService: ReleaseService(transport: transport),
        );
        final progress = <UpdateProgress>[];
        final snapshots = <ReleaseSnapshot>[];
        final res = await svc.checkSources(
          localFolder: emptyLocal,
          includeLocal: true,
          includeMirror: false,
          includeGitHub: true,
          downloadDir: downloads,
          onProgress: progress.add,
          onReleases: snapshots.add,
        );
        expect(res.status, UpdateCheckStatus.updateAvailable);
        expect(res.source, 'github');
        expect(res.usedFallback, isFalse);
        expect(res.candidate!.version, '99.0.0');
        expect(
          res.candidate!.spec.fileName,
          'DocRadar-windows-x64-release.zip',
        );
        expect(res.candidate!.file.existsSync(), isTrue);
        expect(
          sha256.convert(res.candidate!.file.readAsBytesSync()).toString(),
          sha256.convert(zip).toString(),
        );
        expect(snapshots, isNotEmpty);
        expect(snapshots.first.latestManifest?.version, '99.0.0');
        expect(
          progress.any((e) => e.stage == 'downloading' && e.receivedBytes > 0),
          isTrue,
        );
        expect(progress.last.stage, 'done');
        expect(res.attempts.length, 2);
        expect(
          res.attempts.firstWhere((a) => a.source == 'local').status,
          UpdateCheckStatus.noManifest,
        );
      },
    );

    test(
      'falls back from blocked GitHub to HTTPS mirror and verifies SHA-256',
      () async {
        final mirrorManifest = utf8.encode(manifest);
        final transport = _FakeTransport(
          fetchHandler: (uri, headers, maxBytes) async {
            if (uri.host == 'api.github.com') {
              throw UpdateHttpException(
                'Сервер обновлений ограничил запросы (HTTP 403).',
                statusCode: 403,
              );
            }
            if (uri.toString() ==
                'https://mirror.example.com/docradar/docradar_update.json') {
              return _bytesResource(uri, mirrorManifest);
            }
            throw UpdateHttpException('unexpected $uri', statusCode: 404);
          },
          downloadHandler:
              (uri, target, maxBytes, expectedTotal, onProgress) async {
                expect(
                  uri.toString(),
                  'https://mirror.example.com/docradar/DocRadar-windows-x64-release.zip',
                );
                target.parent.createSync(recursive: true);
                await target.writeAsBytes(zip, flush: true);
                onProgress?.call(zip.length, zip.length);
                return zip.length;
              },
        );
        final svc = UpdateService(
          platformKeyOverride: 'windows',
          releaseService: ReleaseService(transport: transport),
        );
        final res = await svc.checkSources(
          localFolder: emptyLocal,
          mirrorSource: 'https://mirror.example.com/docradar/',
          includeLocal: true,
          includeMirror: true,
          includeGitHub: true,
          downloadDir: downloads,
        );
        expect(res.status, UpdateCheckStatus.updateAvailable);
        expect(res.source, 'mirror');
        expect(res.usedFallback, isTrue);
        expect(res.candidate!.version, '99.0.0');
        expect(res.candidate!.file.existsSync(), isTrue);
        expect(
          res.attempts.any((a) => a.source == 'github' && a.failed),
          isTrue,
        );
        expect(res.attempts.any((a) => a.source == 'mirror' && a.ok), isTrue);
      },
    );

    test(
      'rejects corrupted GitHub package and falls back to older valid mirror',
      () async {
        final oldZip = _zipBytes({
          'docradar.exe': [9, 9, 9],
        });
        final oldManifest = _manifest(
          version: '98.0.0',
          build: 98,
          files: {
            'windows': _entry('DocRadar-windows-x64-release.zip', oldZip),
          },
        );
        final newManifest = _manifest(
          version: '99.0.0',
          build: 99,
          files: {'windows': _entry('DocRadar-windows-x64-release.zip', zip)},
        );
        final transport = _FakeTransport(
          fetchHandler: (uri, headers, maxBytes) async {
            if (uri.host == 'api.github.com') {
              return _bytesResource(
                uri,
                utf8.encode(
                  jsonEncode([
                    _releaseJson(
                      tag: 'auto-build-99.0.0-b99',
                      name: 'DocRadar 99',
                      assets: [
                        _assetJson(
                          'docradar_update.json',
                          utf8.encode(newManifest),
                          tag: 'auto-build-99.0.0-b99',
                        ),
                        _assetJson(
                          'DocRadar-windows-x64-release.zip',
                          zip,
                          tag: 'auto-build-99.0.0-b99',
                        ),
                      ],
                    ),
                  ]),
                ),
              );
            }
            if (uri.host == 'github.com' &&
                uri.path.endsWith('/docradar_update.json')) {
              return _bytesResource(uri, utf8.encode(newManifest));
            }
            if (uri.toString() ==
                'https://mirror.example.com/docradar/docradar_update.json') {
              return _bytesResource(uri, utf8.encode(oldManifest));
            }
            throw UpdateHttpException('unexpected $uri', statusCode: 404);
          },
          downloadHandler:
              (uri, target, maxBytes, expectedTotal, onProgress) async {
                target.parent.createSync(recursive: true);
                if (uri.host == 'github.com') {
                  // Same length but tampered bytes -> SHA-256 mismatch.
                  final bad = Uint8List.fromList(zip);
                  bad[bad.length - 1] ^= 0xFF;
                  await target.writeAsBytes(bad, flush: true);
                  return bad.length;
                }
                await target.writeAsBytes(oldZip, flush: true);
                return oldZip.length;
              },
        );
        final svc = UpdateService(
          platformKeyOverride: 'windows',
          releaseService: ReleaseService(transport: transport),
        );
        final res = await svc.checkSources(
          localFolder: emptyLocal,
          mirrorSource: 'https://mirror.example.com/docradar',
          includeLocal: true,
          includeMirror: true,
          includeGitHub: true,
          downloadDir: downloads,
        );
        expect(res.status, UpdateCheckStatus.updateAvailable);
        expect(res.source, 'mirror');
        expect(res.usedFallback, isTrue);
        expect(res.candidate!.version, '98.0.0');
        expect(
          sha256.convert(res.candidate!.file.readAsBytesSync()).toString(),
          sha256.convert(oldZip).toString(),
        );
        final githubAttempt = res.attempts.firstWhere(
          (a) => a.source == 'github',
        );
        expect(githubAttempt.status, UpdateCheckStatus.hashMismatch);
      },
    );

    test('reports combined failure when all sources fail', () async {
      final transport = _FakeTransport(
        fetchHandler: (uri, headers, maxBytes) async {
          throw UpdateHttpException('Нет соединения', statusCode: null);
        },
      );
      final svc = UpdateService(
        platformKeyOverride: 'windows',
        releaseService: ReleaseService(transport: transport),
      );
      final res = await svc.checkSources(
        localFolder: emptyLocal,
        mirrorSource: 'https://mirror.example.com/docradar/',
        includeLocal: true,
        includeMirror: true,
        includeGitHub: true,
        downloadDir: downloads,
      );
      expect(res.hasUpdate, isFalse);
      expect(res.status, UpdateCheckStatus.error);
      expect(res.attempts.where((a) => a.failed).length, 2);
      expect(res.message, contains('Зеркало'));
      expect(res.message, contains('GitHub'));
    });

    test('mirror folder path works as fallback', () async {
      final mirrorDir = Directory(p.join(root.path, 'mirror'))
        ..createSync(recursive: true);
      File(p.join(mirrorDir.path, 'DocRadar-windows-x64-release.zip'))
          .writeAsBytesSync(zip);
      File(p.join(mirrorDir.path, updateManifestFileName))
          .writeAsStringSync(manifest);
      final transport = _FakeTransport(
        fetchHandler: (uri, headers, maxBytes) async {
          throw UpdateHttpException('offline');
        },
      );
      final svc = UpdateService(
        platformKeyOverride: 'windows',
        releaseService: ReleaseService(transport: transport),
      );
      final res = await svc.checkSources(
        localFolder: emptyLocal,
        mirrorSource: mirrorDir.path,
        includeLocal: true,
        includeMirror: true,
        includeGitHub: true,
        downloadDir: downloads,
      );
      expect(res.hasUpdate, isTrue);
      expect(res.source, 'mirror');
      expect(res.candidate!.file.path, contains('mirror'));
    });

    test('real loopback HTTP mirror serves manifest + package via HttpUpdateTransport', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((req) async {
        if (req.uri.path == '/docradar_update.json') {
          req.response.headers.contentType = ContentType.json;
          req.response.add(manifestBytes);
        } else if (req.uri.path == '/DocRadar-windows-x64-release.zip') {
          req.response.headers.contentLength = zip.length;
          req.response.add(zip);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });
      final prev = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prev);
      final svc = UpdateService(platformKeyOverride: 'windows');
      final res = await svc.checkSources(
        localFolder: emptyLocal,
        mirrorSource: 'http://127.0.0.1:${server.port}/',
        includeLocal: true,
        includeMirror: true,
        includeGitHub: false,
        downloadDir: downloads,
      );
      expect(res.status, UpdateCheckStatus.updateAvailable);
      expect(res.source, 'mirror');
      expect(res.candidate!.version, '99.0.0');
      expect(res.candidate!.file.existsSync(), isTrue);
      expect(
        sha256.convert(res.candidate!.file.readAsBytesSync()).toString(),
        sha256.convert(zip).toString(),
      );
    });
  });

  group('AppController releases cache and online update', () {
    test('loads cached releases on init, refreshes and keeps cache on failure', () async {
      final root = Directory.systemTemp.createTempSync('docradar_ctrl_rel_');
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final zip = _zipBytes({
        'docradar.exe': [1, 2, 3],
      });
      final manifestRaw = _manifest(
        version: '99.2.0',
        build: 120,
        files: {'windows': _entry('DocRadar-windows-x64-release.zip', zip)},
      );
      final snapshot = ReleaseSnapshot(
        releases: [
          ReleaseInfo.tryParse(
            _releaseJson(
              tag: 'auto-build-99.2.0-b120',
              name: 'DocRadar 99.2.0',
              assets: [
                _assetJson(
                  'docradar_update.json',
                  utf8.encode(manifestRaw),
                  tag: 'auto-build-99.2.0-b120',
                ),
              ],
            ),
          )!,
        ],
        fetchedAt: DateTime.utc(2026, 12, 24, 10),
        latestManifest: UpdateManifest.tryParse(manifestRaw),
        latestManifestRaw: manifestRaw,
        latestManifestTag: 'auto-build-99.2.0-b120',
      );
      final appDir = Directory(p.join(root.path, 'DocRadar'))
        ..createSync(recursive: true);
      File(p.join(appDir.path, 'releases_cache.json'))
          .writeAsStringSync(jsonEncode(snapshot.toJson()));

      var failNetwork = true;
      final transport = _FakeTransport(
        fetchHandler: (uri, headers, maxBytes) async {
          if (failNetwork) throw UpdateHttpException('Нет соединения');
          if (uri.host == 'api.github.com') {
            return _bytesResource(
              uri,
              utf8.encode(
                jsonEncode([
                  _releaseJson(
                    tag: 'auto-build-99.2.0-b120',
                    name: 'DocRadar 99.2.0',
                    assets: [
                      _assetJson(
                        'docradar_update.json',
                        utf8.encode(manifestRaw),
                        tag: 'auto-build-99.2.0-b120',
                      ),
                    ],
                  ),
                ]),
              ),
            );
          }
          if (uri.path.endsWith('/docradar_update.json')) {
            return _bytesResource(uri, utf8.encode(manifestRaw));
          }
          throw UpdateHttpException('unexpected $uri', statusCode: 404);
        },
      );
      final svc = UpdateService(
        platformKeyOverride: 'windows',
        releaseService: ReleaseService(transport: transport),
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
      });
      await controller.init();
      // Cached data is available offline right after init (even while locked).
      expect(controller.githubReleases, hasLength(1));
      expect(controller.releasesFromCache, isTrue);
      expect(controller.cachedReleaseManifest?.version, '99.2.0');
      expect(controller.releaseHasUpdate, isTrue);

      // Refresh fails -> cached data remains and offline error is exposed.
      final err = await controller.refreshReleases();
      expect(err, isNotNull);
      expect(controller.githubReleases, hasLength(1));
      expect(controller.releasesFromCache, isTrue);
      expect(controller.releasesError, isNotNull);

      // Refresh succeeds -> cache flag cleared and cache file rewritten.
      failNetwork = false;
      final okErr = await controller.refreshReleases();
      expect(okErr, isNull);
      expect(controller.releasesFromCache, isFalse);
      expect(controller.releasesError, isNull);
      expect(controller.releaseSnapshot?.latestManifest?.buildNumber, 120);

      // Payload for the Web client contains public metadata only.
      final payload = await controller.webReleasesPayload();
      expect(payload['current_version'], appVersionName);
      expect(payload['update_available'], isTrue);
      expect((payload['releases'] as List), hasLength(1));
      expect(jsonEncode(payload), isNot(contains('password')));
    });

    test(
      'manual check includes online sources and picks verified GitHub update',
      () async {
        final root = Directory.systemTemp.createTempSync(
          'docradar_ctrl_online_',
        );
        addTearDown(() {
          try {
            root.deleteSync(recursive: true);
          } catch (_) {}
        });
        final zip = _zipBytes({
          'docradar.exe': [5, 6, 7],
        });
        final manifestRaw = _manifest(
          version: '99.3.0',
          build: 130,
          files: {'windows': _entry('DocRadar-windows-x64-release.zip', zip)},
        );
        final transport = _FakeTransport(
          fetchHandler: (uri, headers, maxBytes) async {
            if (uri.host == 'api.github.com') {
              return _bytesResource(
                uri,
                utf8.encode(
                  jsonEncode([
                    _releaseJson(
                      tag: 'auto-build-99.3.0-b130',
                      name: 'DocRadar 99.3.0',
                      assets: [
                        _assetJson(
                          'docradar_update.json',
                          utf8.encode(manifestRaw),
                          tag: 'auto-build-99.3.0-b130',
                        ),
                        _assetJson(
                          'DocRadar-windows-x64-release.zip',
                          zip,
                          tag: 'auto-build-99.3.0-b130',
                        ),
                      ],
                    ),
                  ]),
                ),
              );
            }
            if (uri.path.endsWith('/docradar_update.json')) {
              return _bytesResource(uri, utf8.encode(manifestRaw));
            }
            throw UpdateHttpException('unexpected $uri', statusCode: 404);
          },
          downloadHandler:
              (uri, target, maxBytes, expectedTotal, onProgress) async {
                target.parent.createSync(recursive: true);
                await target.writeAsBytes(zip, flush: true);
                return zip.length;
              },
        );
        final svc = UpdateService(
          platformKeyOverride: 'windows',
          releaseService: ReleaseService(transport: transport),
          windowsUpdater: (c, d, p) async => true,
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
        });
        await controller.init();
        await controller.updateSettings((s) {
          s.autoUpdateEnabled = false;
          s.autoUpdateOnlineEnabled = false;
        });
        expect(await controller.createVault('Correct-Horse-9'), isNotNull);
        controller.acknowledgeRecoveryKey();

        // Even with background online checks off, manual check queries GitHub.
        final res = await controller.checkForUpdates();
        expect(res.status, UpdateCheckStatus.updateAvailable);
        expect(res.source, 'github');
        expect(controller.availableUpdate?.version, '99.3.0');
        expect(controller.releaseSnapshot?.latestManifest?.version, '99.3.0');
        expect(controller.releaseHasUpdate, isTrue);

        final install = await controller.installAvailableUpdate();
        expect(install.ok, isTrue);
        expect(controller.isUnlocked, isFalse);
        // Locking cleaned the downloaded package cache.
        expect(
          controller.updateDownloadsFolder.existsSync() &&
              controller.updateDownloadsFolder.listSync().isNotEmpty,
          isFalse,
        );
      },
    );

    test('offline background check performs zero network calls even with HTTPS mirror', () async {
      final root = Directory.systemTemp.createTempSync(
        'docradar_ctrl_offline_mirror_',
      );
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final transport = _FakeTransport(
        fetchHandler: (uri, headers, maxBytes) async {
          throw UpdateHttpException('network must not be called');
        },
      );
      final svc = UpdateService(
        platformKeyOverride: 'windows',
        releaseService: ReleaseService(transport: transport),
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
      });
      await controller.init();
      await controller.updateSettings((s) {
        s.autoUpdateEnabled = true;
        s.autoUpdateOnlineEnabled = false;
        s.autoUpdateMirrorUrl = 'https://mirror.example.com/docradar/';
        s.autoUpdateFolder = p.join(root.path, 'absent_updates');
      });
      expect(await controller.createVault('Correct-Horse-9'), isNotNull);
      controller.acknowledgeRecoveryKey();
      final sw = Stopwatch()..start();
      while (controller.lastUpdateCheckAt == null &&
          sw.elapsed < const Duration(seconds: 3)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(controller.lastUpdateCheckAt, isNotNull);
      expect(transport.fetchCalls, 0);
      expect(controller.updateCheck?.status, UpdateCheckStatus.noManifest);
    });

    test('failed newer GitHub update is not hidden by an up-to-date secondary source', () async {
      final root = Directory.systemTemp.createTempSync(
        'docradar_newer_failed_',
      );
      addTearDown(() {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {}
      });
      final local = Directory(p.join(root.path, 'updates'))..createSync();
      File(p.join(local.path, updateManifestFileName)).writeAsStringSync(
        _manifest(
          version: appVersionName,
          build: appVersionCode,
          files: {
            'windows': {
              'file_name': 'DocRadar-windows-x64-release.zip',
              'size': 4,
              'sha256': 'a' * 64,
            },
          },
        ),
      );
      final zip = _zipBytes({
        'docradar.exe': [1, 2, 3],
      });
      final newManifest = _manifest(
        version: '99.4.0',
        build: 140,
        files: {'windows': _entry('DocRadar-windows-x64-release.zip', zip)},
      );
      final transport = _FakeTransport(
        fetchHandler: (uri, headers, maxBytes) async {
          if (uri.host == 'api.github.com') {
            return _bytesResource(
              uri,
              utf8.encode(
                jsonEncode([
                  _releaseJson(
                    tag: 'auto-build-99.4.0-b140',
                    name: 'DocRadar 99.4.0',
                    assets: [
                      _assetJson(
                        'docradar_update.json',
                        utf8.encode(newManifest),
                        tag: 'auto-build-99.4.0-b140',
                      ),
                      _assetJson(
                        'DocRadar-windows-x64-release.zip',
                        zip,
                        tag: 'auto-build-99.4.0-b140',
                      ),
                    ],
                  ),
                ]),
              ),
            );
          }
          if (uri.path.endsWith('/docradar_update.json')) {
            return _bytesResource(uri, utf8.encode(newManifest));
          }
          throw UpdateHttpException('unexpected $uri', statusCode: 404);
        },
        downloadHandler:
            (uri, target, maxBytes, expectedTotal, onProgress) async {
              throw UpdateHttpException(
                'Нет соединения с сервером обновлений.',
              );
            },
      );
      final svc = UpdateService(
        platformKeyOverride: 'windows',
        releaseService: ReleaseService(transport: transport),
      );
      final res = await svc.checkSources(
        localFolder: local,
        includeLocal: true,
        includeMirror: false,
        includeGitHub: true,
        downloadDir: Directory(p.join(root.path, 'downloads')),
      );
      expect(res.status, isNot(UpdateCheckStatus.upToDate));
      expect(res.status, isNot(UpdateCheckStatus.updateAvailable));
      expect(res.message, contains('99.4.0'));
      expect(res.message, contains('не удалось его получить'));
      expect(res.latestVersion, '99.4.0');
    });
  });
}
