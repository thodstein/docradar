import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:dio/dio.dart';
import 'package:docradar/core/tunnel/cloudflared_downloader.dart';
import 'package:docradar/core/tunnel/tunnel_manager.dart';
import 'package:docradar/core/tunnel/tunnel_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _RouteAdapter implements HttpClientAdapter {
  _RouteAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Object data, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    status,
    headers: <String, List<String>>{
      'content-type': <String>['application/json'],
    },
  );
}

ResponseBody _bytesBody(List<int> bytes, {int status = 200}) {
  return ResponseBody.fromBytes(
    bytes,
    status,
    headers: <String, List<String>>{
      'content-type': <String>['application/octet-stream'],
      'content-length': <String>['${bytes.length}'],
    },
  );
}

ResponseBody _textBody(String text, {int status = 200}) {
  return ResponseBody.fromString(
    text,
    status,
    headers: <String, List<String>>{
      'content-type': <String>['text/plain'],
    },
  );
}

DioException _networkError(RequestOptions options) {
  return DioException(
    requestOptions: options,
    type: DioExceptionType.connectionError,
  );
}

class _FakeTunnelProcess implements TunnelProcess {
  final StreamController<String> _output = StreamController<String>();
  final Completer<int> _exit = Completer<int>();
  bool killed = false;

  @override
  Stream<String> get output => _output.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  void kill() {
    killed = true;
    if (!_exit.isCompleted) _exit.complete(-1);
    if (!_output.isClosed) unawaited(_output.close());
  }

  void emit(String line) {
    if (!_output.isClosed) _output.add(line);
  }

  void exit(int code) {
    if (!_exit.isCompleted) _exit.complete(code);
    if (!_output.isClosed) unawaited(_output.close());
  }
}

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final sw = Stopwatch()..start();
  while (!condition()) {
    if (sw.elapsed > timeout) {
      fail('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CloudflaredDownloader (W3)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('docradar_tunnel_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('findBinary checks appDir/bin then PATH', () async {
      final binDir = Directory(p.join(tempDir.path, 'bin'));
      await binDir.create(recursive: true);
      final localBinary = File(p.join(binDir.path, 'cloudflared.exe'));
      await localBinary.writeAsString('local');

      var lookupCalls = 0;
      final localDownloader = CloudflaredDownloader(
        binaryName: 'cloudflared.exe',
        isWindows: true,
        pathLookup: (_) async {
          lookupCalls++;
          return 'C:/elsewhere/cloudflared.exe';
        },
      );
      expect(
        await localDownloader.findBinary(appDir: tempDir),
        localBinary.path,
      );
      expect(lookupCalls, 0);

      final emptyDir = Directory(p.join(tempDir.path, 'empty'));
      await emptyDir.create();
      final pathDownloader = CloudflaredDownloader(
        binaryName: 'cloudflared.exe',
        isWindows: true,
        pathLookup: (_) async => ' C:/tools/cloudflared.exe \n',
      );
      expect(
        await pathDownloader.findBinary(appDir: emptyDir),
        'C:/tools/cloudflared.exe',
      );

      final missingDownloader = CloudflaredDownloader(
        binaryName: 'cloudflared.exe',
        isWindows: true,
        pathLookup: (_) async => null,
      );
      expect(await missingDownloader.findBinary(appDir: emptyDir), isNull);
    });

    test('ensureBinary downloads, verifies and reports progress', () async {
      final binaryBytes = utf8.encode('fake-cloudflared-binary-v1');
      final sha = crypto.sha256.convert(binaryBytes).toString();
      const releasesUrl = 'https://api.github.invalid/releases/latest';
      const downloadUrl = 'https://downloads.invalid/cloudflared.exe';
      final adapter = _RouteAdapter((options) async {
        if (options.uri.toString() == releasesUrl) {
          return _jsonBody(<String, dynamic>{
            'assets': <Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'cloudflared-windows-amd64.exe',
                'browser_download_url': downloadUrl,
                'digest': 'sha256:$sha',
              },
            ],
          });
        }
        if (options.uri.toString() == downloadUrl) {
          return _bytesBody(binaryBytes);
        }
        throw _networkError(options);
      });
      final downloader = CloudflaredDownloader(
        dio: Dio()..httpClientAdapter = adapter,
        releasesUrl: releasesUrl,
        binaryName: 'cloudflared.exe',
        isWindows: true,
        pathLookup: (_) async => null,
      );
      final progress = <String>[];
      final values = <double>[];
      final file = await downloader.ensureBinary(
        appDir: tempDir,
        onProgress: (stage, value) {
          progress.add(stage);
          values.add(value);
        },
      );

      expect(file.path, p.join(tempDir.path, 'bin', 'cloudflared.exe'));
      expect(await file.exists(), isTrue);
      expect(await file.readAsBytes(), binaryBytes);
      expect(await File('${file.path}.part').exists(), isFalse);
      expect(
        progress,
        containsAll(<String>[
          'checking',
          'release',
          'downloading',
          'verifying',
          'done',
        ]),
      );
      expect(values.every((value) => value >= 0.0 && value <= 1.0), isTrue);
      expect(values.last, 1.0);
      expect(adapter.requests, hasLength(2));
      expect(adapter.requests[0].uri.toString(), releasesUrl);
      expect(adapter.requests[1].uri.toString(), downloadUrl);
      expect(adapter.requests[1].responseType, ResponseType.stream);
      expect(await CloudflaredDownloader.sha256File(file), sha);
      expect(await downloader.findBinary(appDir: tempDir), file.path);
    });

    test('ensureBinary fails closed when digest is missing', () async {
      const releasesUrl = 'https://api.github.invalid/releases/latest';
      const downloadUrl = 'https://downloads.invalid/cloudflared.exe';
      final adapter = _RouteAdapter((options) async {
        if (options.uri.toString() == releasesUrl) {
          return _jsonBody(<String, dynamic>{
            'assets': <Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'cloudflared-windows-amd64.exe',
                'browser_download_url': downloadUrl,
              },
            ],
          });
        }
        throw _networkError(options);
      });
      final downloader = CloudflaredDownloader(
        dio: Dio()..httpClientAdapter = adapter,
        releasesUrl: releasesUrl,
        binaryName: 'cloudflared.exe',
        isWindows: true,
        pathLookup: (_) async => null,
      );
      await expectLater(
        downloader.ensureBinary(appDir: tempDir),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('missing_sha256_digest'),
          ),
        ),
      );
      expect(
        await File(p.join(tempDir.path, 'bin', 'cloudflared.exe')).exists(),
        isFalse,
      );
      expect(adapter.requests, hasLength(1));
    });

    test('ensureBinary rejects checksum mismatch and removes .part', () async {
      final binaryBytes = utf8.encode('tampered-cloudflared-binary');
      const releasesUrl = 'https://api.github.invalid/releases/latest';
      const downloadUrl = 'https://downloads.invalid/cloudflared.exe';
      final adapter = _RouteAdapter((options) async {
        if (options.uri.toString() == releasesUrl) {
          return _jsonBody(<String, dynamic>{
            'assets': <Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'cloudflared-windows-amd64.exe',
                'browser_download_url': downloadUrl,
                'digest': 'sha256:${'0' * 64}',
              },
            ],
          });
        }
        if (options.uri.toString() == downloadUrl) {
          return _bytesBody(binaryBytes);
        }
        throw _networkError(options);
      });
      final downloader = CloudflaredDownloader(
        dio: Dio()..httpClientAdapter = adapter,
        releasesUrl: releasesUrl,
        binaryName: 'cloudflared.exe',
        isWindows: true,
        pathLookup: (_) async => null,
      );
      final progress = <String>[];
      await expectLater(
        downloader.ensureBinary(
          appDir: tempDir,
          onProgress: (stage, _) => progress.add(stage),
        ),
        throwsA(
          isA<TunnelException>().having(
            (error) => error.message,
            'message',
            'checksum_mismatch',
          ),
        ),
      );
      final target = File(p.join(tempDir.path, 'bin', 'cloudflared.exe'));
      expect(await target.exists(), isFalse);
      expect(await File('${target.path}.part').exists(), isFalse);
      expect(progress.contains('done'), isFalse);
    });

    test('ensureBinary supports separate checksum asset', () async {
      final binaryBytes = utf8.encode('checksum-asset-cloudflared');
      final sha = crypto.sha256.convert(binaryBytes).toString();
      const releasesUrl = 'https://api.github.invalid/releases/latest';
      const downloadUrl = 'https://downloads.invalid/cloudflared.exe';
      const checksumUrl = 'https://downloads.invalid/cloudflared.exe.sha256';
      final adapter = _RouteAdapter((options) async {
        final uri = options.uri.toString();
        if (uri == releasesUrl) {
          return _jsonBody(<String, dynamic>{
            'assets': <Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'cloudflared-windows-amd64.exe',
                'browser_download_url': downloadUrl,
              },
              <String, dynamic>{
                'name': 'cloudflared-windows-amd64.exe.sha256',
                'browser_download_url': checksumUrl,
              },
            ],
          });
        }
        if (uri == checksumUrl) {
          return _textBody('$sha  cloudflared-windows-amd64.exe\n');
        }
        if (uri == downloadUrl) {
          return _bytesBody(binaryBytes);
        }
        throw _networkError(options);
      });
      final downloader = CloudflaredDownloader(
        dio: Dio()..httpClientAdapter = adapter,
        releasesUrl: releasesUrl,
        binaryName: 'cloudflared.exe',
        isWindows: true,
        pathLookup: (_) async => null,
      );
      final file = await downloader.ensureBinary(appDir: tempDir);
      expect(await file.readAsBytes(), binaryBytes);
      expect(await File('${file.path}.part').exists(), isFalse);
      expect(adapter.requests, hasLength(3));
    });

    test('ensureBinary extracts verified macOS .tgz archive', () async {
      final binaryBytes = utf8.encode('fake-darwin-cloudflared-binary');
      final archive = Archive()
        ..addFile(ArchiveFile('cloudflared', binaryBytes.length, binaryBytes));
      final tgz = GZipEncoder().encode(TarEncoder().encode(archive));
      final sha = crypto.sha256.convert(tgz).toString();
      const releasesUrl = 'https://api.github.invalid/releases/latest';
      const downloadUrl = 'https://downloads.invalid/cloudflared-darwin.tgz';
      final adapter = _RouteAdapter((options) async {
        if (options.uri.toString() == releasesUrl) {
          return _jsonBody(<String, dynamic>{
            'assets': <Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'cloudflared-darwin-amd64.tgz',
                'browser_download_url': downloadUrl,
                'digest': 'sha256:$sha',
              },
            ],
          });
        }
        if (options.uri.toString() == downloadUrl) {
          return _bytesBody(tgz);
        }
        throw _networkError(options);
      });
      final downloader = CloudflaredDownloader(
        dio: Dio()..httpClientAdapter = adapter,
        releasesUrl: releasesUrl,
        binaryName: 'cloudflared',
        isWindows: false,
        isMacOS: true,
        pathLookup: (_) async => null,
      );
      final file = await downloader.ensureBinary(appDir: tempDir);
      expect(file.path, p.join(tempDir.path, 'bin', 'cloudflared'));
      expect(await file.readAsBytes(), binaryBytes);
      expect(await File('${file.path}.archive.tgz').exists(), isFalse);
      expect(await File('${file.path}.extract').exists(), isFalse);
    });

    test('downloadVerified verifies and cleans up on failure', () async {
      final binaryBytes = utf8.encode('verified-direct-download');
      final sha = crypto.sha256.convert(binaryBytes).toString();
      final target = File(p.join(tempDir.path, 'direct.bin'));
      final progress = <String>[];
      final result = await CloudflaredDownloader.downloadVerified(
        url: Uri.parse('https://downloads.invalid/direct.bin'),
        expectedSha256: 'sha256:${sha.toUpperCase()}',
        target: target,
        downloader: (uri, part) async {
          await part.writeAsBytes(binaryBytes, flush: true);
        },
        onProgress: (received, total) => progress.add('$received/$total'),
      );
      expect(result.path, target.path);
      expect(await target.readAsBytes(), binaryBytes);
      expect(await File('${target.path}.part').exists(), isFalse);
      expect(progress.last, '${binaryBytes.length}/${binaryBytes.length}');

      final existingTarget = File(p.join(tempDir.path, 'existing.bin'));
      await existingTarget.writeAsString('old-content');
      await expectLater(
        CloudflaredDownloader.downloadVerified(
          url: Uri.parse('https://downloads.invalid/bad.bin'),
          expectedSha256: 'f' * 64,
          target: existingTarget,
          downloader: (uri, part) async {
            await part.writeAsBytes(binaryBytes, flush: true);
          },
        ),
        throwsA(
          isA<TunnelException>().having(
            (error) => error.message,
            'message',
            'checksum_mismatch',
          ),
        ),
      );
      expect(await existingTarget.readAsString(), 'old-content');
      expect(await File('${existingTarget.path}.part').exists(), isFalse);

      final failingTarget = File(p.join(tempDir.path, 'failing.bin'));
      await expectLater(
        CloudflaredDownloader.downloadVerified(
          url: Uri.parse('https://downloads.invalid/fail.bin'),
          expectedSha256: sha,
          target: failingTarget,
          downloader: (uri, part) async {
            await part.writeAsBytes(binaryBytes, flush: true);
            throw StateError('download aborted');
          },
        ),
        throwsA(isA<StateError>()),
      );
      expect(await failingTarget.exists(), isFalse);
      expect(await File('${failingTarget.path}.part').exists(), isFalse);

      final hello = File(p.join(tempDir.path, 'hello.txt'));
      await hello.writeAsString('hello');
      expect(
        await CloudflaredDownloader.sha256File(hello),
        crypto.sha256.convert(utf8.encode('hello')).toString(),
      );
    });
  });

  group('TunnelManager (W3)', () {
    TunnelManager buildManager({
      required Future<TunnelProcess> Function(String, List<String>) starter,
      required Future<bool> Function(Uri) health,
      List<Duration> backoff = const <Duration>[Duration(milliseconds: 15)],
      Duration healthTimeout = const Duration(seconds: 1),
      String tailscalePath = 'C:/tools/tailscale.exe',
    }) {
      return TunnelManager(
        localPort: 47821,
        cloudflaredPath: 'C:/tools/cloudflared.exe',
        tailscalePath: tailscalePath,
        processStarter: starter,
        healthChecker: health,
        restartBackoff: backoff,
        healthTimeout: healthTimeout,
      );
    }

    test('quick tunnel parses URL, healthchecks and reports online', () async {
      final process = _FakeTunnelProcess();
      String? executable;
      List<String>? arguments;
      Uri? healthUri;
      final manager = buildManager(
        starter: (exe, args) async {
          executable = exe;
          arguments = args;
          process.emit('INF |  https://bright-test-name.trycloudflare.com  |');
          return process;
        },
        health: (uri) async {
          healthUri = uri;
          return true;
        },
      );
      final statuses = <TunnelStatus>[];
      final sub = manager.stream.listen((state) => statuses.add(state.status));
      final result = await manager.start(mode: TunnelMode.quick);
      await Future<void>.delayed(Duration.zero);

      expect(executable, 'C:/tools/cloudflared.exe');
      expect(arguments, <String>['tunnel', '--url', 'http://127.0.0.1:47821']);
      expect(result.status, TunnelStatus.online);
      expect(result.mode, TunnelMode.quick);
      expect(result.publicUrl, 'https://bright-test-name.trycloudflare.com');
      expect(result.localUrl, 'http://127.0.0.1:47821');
      expect(result.updatedAt, isNotNull);
      expect(result.restartCount, 0);
      expect(manager.state, result);
      expect(manager.isRunning, isTrue);
      expect(
        healthUri,
        Uri.parse('https://bright-test-name.trycloudflare.com/api/v1/health'),
      );
      expect(process.killed, isFalse);
      expect(
        statuses,
        containsAllInOrder(<TunnelStatus>[
          TunnelStatus.starting,
          TunnelStatus.online,
        ]),
      );

      await sub.cancel();
      await manager.stop();
      expect(process.killed, isTrue);
      expect(manager.state.status, TunnelStatus.offline);
      expect(manager.isRunning, isFalse);
      await manager.stop();
      await manager.dispose();
    });

    test(
      'preferred protocol http2 is passed and falls back to auto on failure',
      () async {
        final processes = <_FakeTunnelProcess>[];
        final allArgs = <List<String>>[];
        var healthCalls = 0;
        final manager = TunnelManager(
          localPort: 47821,
          cloudflaredPath: 'C:/tools/cloudflared.exe',
          preferredProtocol: 'http2',
          healthTimeout: const Duration(milliseconds: 120),
          processStarter: (exe, args) async {
            allArgs.add(List<String>.from(args));
            final process = _FakeTunnelProcess();
            processes.add(process);
            process.emit('https://proto-${processes.length}.trycloudflare.com');
            return process;
          },
          healthChecker: (uri) async {
            healthCalls++;
            // First attempt (http2) fails, fallback (auto) succeeds.
            return processes.length >= 2 &&
                uri.host == 'proto-2.trycloudflare.com';
          },
        );
        final result = await manager.start(mode: TunnelMode.quick);
        expect(result.status, TunnelStatus.online);
        expect(result.publicUrl, 'https://proto-2.trycloudflare.com');
        expect(allArgs, hasLength(2));
        expect(allArgs[0], <String>[
          'tunnel',
          '--url',
          'http://127.0.0.1:47821',
          '--protocol',
          'http2',
        ]);
        expect(allArgs[1], <String>[
          'tunnel',
          '--url',
          'http://127.0.0.1:47821',
        ]);
        expect(processes.first.killed, isTrue);
        expect(processes[1].killed, isFalse);
        expect(healthCalls, greaterThanOrEqualTo(2));
        await manager.stop();
        await manager.dispose();
      },
    );

    test('health check failure returns error and kills process', () async {
      final process = _FakeTunnelProcess();
      final manager = buildManager(
        starter: (exe, args) async {
          process.emit('https://unhealthy.trycloudflare.com');
          return process;
        },
        health: (_) async => false,
      );
      final result = await manager.start(mode: TunnelMode.quick);
      expect(result.status, TunnelStatus.error);
      expect(result.message, 'health_check_failed');
      expect(result.publicUrl, isNull);
      expect(process.killed, isTrue);
      expect(manager.isRunning, isFalse);
      await manager.stop();
      await manager.dispose();
    });

    test('transient health-check failure is retried until healthy', () async {
      final process = _FakeTunnelProcess();
      var calls = 0;
      final manager = buildManager(
        starter: (exe, args) async {
          process.emit('https://eventual.trycloudflare.com');
          return process;
        },
        health: (_) async {
          calls++;
          return calls >= 3;
        },
        healthTimeout: const Duration(seconds: 3),
        backoff: const <Duration>[Duration(milliseconds: 15)],
      );
      final result = await manager.start(mode: TunnelMode.quick);
      expect(result.status, TunnelStatus.online);
      expect(calls, greaterThanOrEqualTo(3));
      await manager.stop();
      await manager.dispose();
      expect(process.killed, isTrue);
    });

    test('process exit before URL returns error and defers restart', () async {
      final process = _FakeTunnelProcess();
      var healthCalls = 0;
      final manager = buildManager(
        starter: (exe, args) async {
          process.exit(1);
          return process;
        },
        health: (_) async {
          healthCalls++;
          return true;
        },
        backoff: const <Duration>[Duration(milliseconds: 60)],
      );
      final result = await manager.start(mode: TunnelMode.quick);
      expect(result.status, TunnelStatus.error);
      expect(result.message, 'process_exited_before_url');
      expect(healthCalls, 0);
      expect(process.killed, isTrue);
      await manager.stop();
      expect(manager.state.status, TunnelStatus.offline);
      await manager.dispose();
    });

    test('named tunnel requires token/domain and normalizes URL', () async {
      final process = _FakeTunnelProcess();
      List<String>? arguments;
      Uri? healthUri;
      final manager = buildManager(
        starter: (exe, args) async {
          arguments = args;
          return process;
        },
        health: (uri) async {
          healthUri = uri;
          return true;
        },
      );
      final missing = await manager.start(mode: TunnelMode.named);
      expect(missing.status, TunnelStatus.error);
      expect(missing.message, 'named_tunnel_requires_token_and_domain');
      expect(arguments, isNull);
      expect(manager.isRunning, isFalse);

      final result = await manager.start(
        mode: TunnelMode.named,
        token: ' tok-123 ',
        domain: ' http://docs.example.ru/ ',
      );
      expect(result.status, TunnelStatus.online);
      expect(result.publicUrl, 'https://docs.example.ru');
      expect(result.localUrl, 'http://127.0.0.1:47821');
      expect(arguments, <String>['tunnel', 'run', '--token', 'tok-123']);
      expect(healthUri, Uri.parse('https://docs.example.ru/api/v1/health'));
      expect(process.killed, isFalse);

      await manager.stop();
      await manager.dispose();
    });

    test(
      'tailscale funnel uses tailscale executable and parses ts.net',
      () async {
        final process = _FakeTunnelProcess();
        String? executable;
        List<String>? arguments;
        final manager = buildManager(
          starter: (exe, args) async {
            executable = exe;
            arguments = args;
            process.emit(
              'Available on the internet: https://my-pc.tail1234.ts.net',
            );
            return process;
          },
          health: (_) async => true,
          tailscalePath: 'C:/custom/tailscale.exe',
        );
        final result = await manager.start(mode: TunnelMode.tailscale);
        expect(result.status, TunnelStatus.online);
        expect(result.mode, TunnelMode.tailscale);
        expect(result.publicUrl, 'https://my-pc.tail1234.ts.net');
        expect(executable, 'C:/custom/tailscale.exe');
        expect(arguments, <String>['funnel', '47821']);
        await manager.stop();
        await manager.dispose();
      },
    );

    test('process start failure returns error state', () async {
      var healthCalls = 0;
      final manager = buildManager(
        starter: (exe, args) => throw StateError('binary missing'),
        health: (_) async {
          healthCalls++;
          return true;
        },
      );
      final result = await manager.start(mode: TunnelMode.quick);
      expect(result.status, TunnelStatus.error);
      expect(result.message, 'process_start_failed');
      expect(result.publicUrl, isNull);
      expect(healthCalls, 0);
      expect(manager.isRunning, isFalse);
      await manager.dispose();
    });

    test('url timeout returns error and kills process', () async {
      final process = _FakeTunnelProcess();
      var healthCalls = 0;
      final manager = buildManager(
        starter: (exe, args) async => process,
        health: (_) async {
          healthCalls++;
          return true;
        },
        healthTimeout: const Duration(milliseconds: 40),
      );
      final result = await manager.start(mode: TunnelMode.quick);
      expect(result.status, TunnelStatus.error);
      expect(result.message, 'url_timeout');
      expect(healthCalls, 0);
      expect(process.killed, isTrue);
      await manager.stop();
      await manager.dispose();
    });

    test(
      'watchdog restarts with backoff and increments restartCount',
      () async {
        final processes = <_FakeTunnelProcess>[];
        final urls = <String>[
          'https://first-tunnel.trycloudflare.com',
          'https://second-tunnel.trycloudflare.com',
          'https://third-tunnel.trycloudflare.com',
        ];
        final manager = buildManager(
          starter: (exe, args) async {
            final process = _FakeTunnelProcess();
            processes.add(process);
            final index = processes.length - 1;
            if (index < urls.length) process.emit('INF ${urls[index]}');
            return process;
          },
          health: (_) async => true,
          backoff: const <Duration>[
            Duration(milliseconds: 15),
            Duration(milliseconds: 60),
          ],
        );

        final first = await manager.start(mode: TunnelMode.quick);
        expect(first.status, TunnelStatus.online);
        expect(first.publicUrl, urls[0]);
        expect(first.restartCount, 0);
        expect(processes, hasLength(1));

        processes[0].exit(1);
        await Future<void>.delayed(Duration.zero);
        expect(manager.state.status, TunnelStatus.starting);
        expect(manager.state.message, 'reconnecting');
        await _waitFor(
          () =>
              processes.length == 2 &&
              manager.state.status == TunnelStatus.online,
        );
        expect(manager.state.publicUrl, urls[1]);
        expect(manager.state.restartCount, 1);
        expect(processes[0].killed, isFalse);

        processes[1].exit(2);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(processes, hasLength(2));
        await _waitFor(
          () =>
              processes.length == 3 &&
              manager.state.status == TunnelStatus.online,
        );
        expect(manager.state.publicUrl, urls[2]);
        expect(manager.state.restartCount, 2);

        await manager.stop();
        expect(processes[2].killed, isTrue);
        expect(manager.state.status, TunnelStatus.offline);
        await manager.dispose();
      },
    );

    test('stop during backoff cancels restart', () async {
      final processes = <_FakeTunnelProcess>[];
      final manager = buildManager(
        starter: (exe, args) async {
          final process = _FakeTunnelProcess();
          processes.add(process);
          if (processes.length == 1) {
            process.emit('https://stopped.trycloudflare.com');
          }
          return process;
        },
        health: (_) async => true,
        backoff: const <Duration>[Duration(milliseconds: 80)],
      );
      final result = await manager.start(mode: TunnelMode.quick);
      expect(result.status, TunnelStatus.online);
      processes[0].exit(1);
      await Future<void>.delayed(Duration.zero);
      expect(manager.state.status, TunnelStatus.starting);
      await manager.stop();
      expect(manager.state.status, TunnelStatus.offline);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(processes, hasLength(1));
      expect(manager.isRunning, isFalse);
      await manager.dispose();
    });

    test(
      'keepAlive recovers automatically after initial url_timeout and reaches online',
      () async {
        final processes = <_FakeTunnelProcess>[];
        var attempts = 0;
        final manager = TunnelManager(
          localPort: 47821,
          cloudflaredPath: 'C:/tools/cloudflared.exe',
          processStarter: (exe, args) async {
            attempts++;
            final process = _FakeTunnelProcess();
            processes.add(process);
            if (attempts >= 2) {
              process.emit('https://recovered-timeout.trycloudflare.com');
            }
            return process;
          },
          healthChecker: (_) async => true,
          restartBackoff: const <Duration>[
            Duration(milliseconds: 15),
            Duration(milliseconds: 30),
          ],
          healthTimeout: const Duration(milliseconds: 40),
          keepAlive: true,
        );

        final first = await manager.start(mode: TunnelMode.quick);
        expect(first.status, TunnelStatus.error);
        expect(first.message, 'url_timeout');
        expect(processes.first.killed, isTrue);

        await _waitFor(
          () =>
              attempts >= 2 &&
              manager.state.status == TunnelStatus.online,
        );
        expect(
          manager.state.publicUrl,
          'https://recovered-timeout.trycloudflare.com',
        );
        expect(manager.state.restartCount, greaterThanOrEqualTo(1));

        await manager.stop();
        expect(manager.state.status, TunnelStatus.offline);
        await manager.dispose();
      },
    );

    test(
      'periodic monitor detects stale online tunnel, kills it and restarts with fresh URL',
      () async {
        final processes = <_FakeTunnelProcess>[];
        var healthy = true;
        final manager = TunnelManager(
          localPort: 47821,
          cloudflaredPath: 'C:/tools/cloudflared.exe',
          processStarter: (exe, args) async {
            final process = _FakeTunnelProcess();
            processes.add(process);
            process.emit('https://monitored-${processes.length}.trycloudflare.com');
            return process;
          },
          healthChecker: (uri) async {
            if (uri.host == 'monitored-2.trycloudflare.com') return true;
            return healthy;
          },
          restartBackoff: const <Duration>[Duration(milliseconds: 15)],
          healthTimeout: const Duration(milliseconds: 200),
          keepAlive: true,
          monitorInterval: const Duration(milliseconds: 30),
          monitorFailureThreshold: 2,
        );

        final first = await manager.start(mode: TunnelMode.quick);
        expect(first.status, TunnelStatus.online);
        expect(first.publicUrl, 'https://monitored-1.trycloudflare.com');

        // Simulate a frozen/dropped tunnel whose process has not exited yet.
        healthy = false;
        await _waitFor(
          () =>
              processes.length >= 2 &&
              manager.state.status == TunnelStatus.online &&
              manager.state.publicUrl ==
                  'https://monitored-2.trycloudflare.com',
        );
        expect(processes[0].killed, isTrue);
        expect(processes[1].killed, isFalse);
        expect(manager.state.restartCount, greaterThanOrEqualTo(1));

        await manager.stop();
        expect(processes[1].killed, isTrue);
        await manager.dispose();
      },
    );
  });
}
