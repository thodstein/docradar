import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'tunnel_state.dart';

/// Error raised by tunnel operations, including checksum-verified downloads.
class TunnelException implements Exception {
  TunnelException(this.message);

  final String message;

  @override
  String toString() => 'TunnelException: $message';
}

/// Minimal abstraction over a spawned tunnel process, injectable in tests.
abstract class TunnelProcess {
  Stream<String> get output;
  Future<int> get exitCode;
  void kill();
}

typedef TunnelProcessStarter = Future<TunnelProcess> Function(
  String executable,
  List<String> arguments,
);

/// Starts, health-checks and supervises a public tunnel
/// (Cloudflare Quick Tunnel, Cloudflare Named Tunnel or Tailscale Funnel).
class TunnelManager {
  TunnelManager({
    required this.localPort,
    required this.cloudflaredPath,
    this.tailscalePath = 'tailscale',
    TunnelProcessStarter? processStarter,
    Future<bool> Function(Uri uri)? healthChecker,
    List<Duration> restartBackoff = const <Duration>[
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 15),
    ],
    this.healthTimeout = const Duration(seconds: 20),
    this.preferredProtocol,
    this.keepAlive = false,
    this.monitorInterval,
    this.monitorFailureThreshold = 2,
  }) : _processStarter = processStarter ?? _defaultProcessStarter,
       _healthChecker = healthChecker ?? _defaultHealthChecker,
       _restartBackoff = List<Duration>.unmodifiable(restartBackoff);

  final int localPort;
  final String cloudflaredPath;
  final String tailscalePath;
  final TunnelProcessStarter _processStarter;
  final Future<bool> Function(Uri uri) _healthChecker;
  final List<Duration> _restartBackoff;
  final Duration healthTimeout;

  /// When `true`, transient startup/runtime failures keep retrying with
  /// capped backoff until [stop] or [dispose] is called. Fatal config errors
  /// (`named_tunnel_requires_token_and_domain`) still stop immediately.
  final bool keepAlive;

  /// Optional periodic liveness check interval while [TunnelStatus.online].
  /// When `null`, no background monitor timer is started.
  final Duration? monitorInterval;

  /// Number of consecutive failed monitor probes before restarting the tunnel.
  final int monitorFailureThreshold;

  /// Preferred `cloudflared --protocol` value (the app passes `http2`). TCP/
  /// HTTP2 is reliable on networks where UDP/QUIC is throttled or silently
  /// dropped; if the preferred protocol fails the health check, [start] retries
  /// once with the alternative (`auto`/QUIC when `http2` was used, and vice
  /// versa). `null` keeps cloudflared's automatic choice.
  final String? preferredProtocol;

  final StreamController<TunnelState> _controller =
      StreamController<TunnelState>.broadcast();

  TunnelState _state = const TunnelState(status: TunnelStatus.offline);
  _TunnelRun? _run;
  Timer? _restartTimer;
  Timer? _monitorTimer;
  bool _monitorInFlight = false;
  int _consecutiveMonitorFailures = 0;
  TunnelMode? _lastMode;
  String? _lastToken;
  String? _lastDomain;
  String? _protocol;
  int _restartCount = 0;
  int _backoffStep = 0;
  bool _active = false;
  bool _disposed = false;

  TunnelState get state => _state;

  bool get isRunning =>
      _state.status == TunnelStatus.starting ||
      _state.status == TunnelStatus.online;

  Stream<TunnelState> get stream => _controller.stream;

  String get _localUrl => 'http://127.0.0.1:$localPort';

  Future<TunnelState> start({
    required TunnelMode mode,
    String? token,
    String? domain,
  }) async {
    if (_disposed) {
      throw StateError('TunnelManager is disposed');
    }
    await stop();
    final normalizedToken = token?.trim();
    final normalizedDomain = domain?.trim();
    if (mode == TunnelMode.named &&
        ((normalizedToken == null || normalizedToken.isEmpty) ||
            (normalizedDomain == null || normalizedDomain.isEmpty))) {
      _emit(
        TunnelState(
          status: TunnelStatus.error,
          mode: mode,
          localUrl: _localUrl,
          message: 'named_tunnel_requires_token_and_domain',
          restartCount: _restartCount,
        ),
      );
      return _state;
    }
    _restartCount = 0;
    _backoffStep = 0;
    _lastMode = mode;
    _lastToken = normalizedToken;
    _lastDomain = normalizedDomain;
    final preferred = (preferredProtocol ?? '').trim();
    _protocol = mode == TunnelMode.tailscale
        ? null
        : (preferred.isEmpty ? null : preferred);
    _active = true;
    var state = await _launch(
      mode: mode,
      token: normalizedToken,
      domain: normalizedDomain,
      isRestart: false,
      protocol: _protocol,
    );
    if (mode != TunnelMode.tailscale &&
        preferred.isNotEmpty &&
        state.status == TunnelStatus.error &&
        _shouldRetryWithAlternativeProtocol(state.message) &&
        _active &&
        !_disposed) {
      // Cancel the watchdog restart scheduled by the failed attempt and retry
      // once with the other transport protocol (http2 <-> auto/QUIC).
      _restartTimer?.cancel();
      _restartTimer = null;
      _restartCount = 0;
      _backoffStep = 0;
      _protocol = _protocol == 'http2' ? null : 'http2';
      state = await _launch(
        mode: mode,
        token: normalizedToken,
        domain: normalizedDomain,
        isRestart: false,
        protocol: _protocol,
      );
    }
    return state;
  }

  bool _shouldRetryWithAlternativeProtocol(String? message) {
    return message == 'health_check_failed' ||
        message == 'process_exited' ||
        message == 'process_exited_before_url' ||
        message == 'url_not_found';
  }

  /// Stops the tunnel and kills its process. Idempotent.
  Future<void> stop() async {
    _active = false;
    _stopMonitor();
    _restartTimer?.cancel();
    _restartTimer = null;
    final run = _run;
    _run = null;
    if (run != null) {
      _stopMonitor();
    run.stopping = true;
      if (!run.stopCompleter.isCompleted) {
        run.stopCompleter.complete();
      }
      final sub = run.outputSub;
      run.outputSub = null;
      if (sub != null) unawaited(sub.cancel());
      await _terminateRun(run);
    }
    if (_state.status != TunnelStatus.offline ||
        _state.publicUrl != null ||
        _state.message != null) {
      _emit(
        TunnelState(
          status: TunnelStatus.offline,
          mode: _state.mode,
          localUrl: _localUrl,
          restartCount: _state.restartCount,
        ),
      );
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stop();
    await _controller.close();
  }

  Future<TunnelState> _launch({
    required TunnelMode mode,
    required String? token,
    required String? domain,
    required bool isRestart,
    String? protocol,
  }) async {
    final run = _TunnelRun(mode: mode, localUrl: _localUrl);
    _run = run;
    _emit(
      TunnelState(
        status: TunnelStatus.starting,
        mode: mode,
        localUrl: run.localUrl,
        message: isRestart ? 'restarting' : 'starting',
        restartCount: _restartCount,
      ),
    );

    final executable = mode == TunnelMode.tailscale
        ? tailscalePath
        : cloudflaredPath;
    final protocolArgs = protocol == null
        ? const <String>[]
        : <String>['--protocol', protocol];
    final arguments = switch (mode) {
      TunnelMode.quick => <String>[
        'tunnel',
        '--url',
        'http://127.0.0.1:$localPort',
        ...protocolArgs,
      ],
      TunnelMode.named => <String>[
        'tunnel',
        'run',
        '--token',
        token ?? '',
        ...protocolArgs,
      ],
      TunnelMode.tailscale => <String>['funnel', '$localPort'],
    };

    Future<TunnelProcess> startFuture;
    try {
      startFuture = _processStarter(executable, arguments);
    } catch (_) {
      return _fail(run, 'process_start_failed', keepRestart: keepAlive);
    }
    unawaited(
      startFuture.then<void>((process) {
        if (_disposed || !_active || run.stopping || !identical(_run, run)) {
          process.kill();
        }
      }, onError: (Object _) {}),
    );

    TunnelProcess process;
    try {
      process = await _guard(run, startFuture);
    } on _StopSignal {
      return _finishStopped(run);
    } catch (_) {
      return _fail(run, 'process_start_failed', keepRestart: keepAlive);
    }

    if (_disposed || !_active || run.stopping || !identical(_run, run)) {
      run.process = process;
      await _terminateRun(run);
      return _state;
    }

    run.process = process;
    run.outputSub = process.output.listen(
      (line) {
        if (run.url != null || run.stopping) return;
        final parsed = _extractUrl(mode, line);
        if (parsed != null) {
          final normalized = _stripTrailingSlash(parsed);
          run.url = normalized;
          if (!run.urlCompleter.isCompleted) {
            run.urlCompleter.complete(normalized);
          }
        }
      },
      onError: (Object _) {},
      onDone: () {},
      cancelOnError: false,
    );

    unawaited(
      process.exitCode.then<void>(
        (code) => _onProcessExit(run, code),
        onError: (Object _) => _onProcessExit(run, -1),
      ),
    );

    final String publicUrl;
    if (mode == TunnelMode.named) {
      publicUrl = _normalizeDomain(domain ?? '');
    } else {
      try {
        publicUrl = await _guard(run, _waitForUrl(run).timeout(healthTimeout));
      } on _StopSignal {
        return _finishStopped(run);
      } on TimeoutException {
        if (run.stopping || _disposed || !_active) {
          return _finishStopped(run);
        }
        return _fail(run, 'url_timeout', keepRestart: keepAlive);
      } catch (_) {
        if (run.stopping || _disposed || !_active) {
          return _finishStopped(run);
        }
        final keepRestart =
            (keepAlive || run.restartScheduled) && _active && !_disposed;
        return _fail(
          run,
          run.exited ? 'process_exited_before_url' : 'url_not_found',
          keepRestart: keepRestart,
        );
      }
    }

    if (_disposed || !_active || run.stopping || !identical(_run, run)) {
      return _finishStopped(run);
    }

    // Retry the external health check until healthTimeout: a fresh quick
    // tunnel URL often needs a few seconds for DNS/TLS propagation.
    bool healthy = false;
    final healthUri = Uri.parse(
      '${_stripTrailingSlash(publicUrl)}/api/v1/health',
    );
    final deadline = DateTime.now().add(healthTimeout);
    while (true) {
      if (_disposed || !_active || run.stopping || !identical(_run, run)) {
        return _finishStopped(run);
      }
      if (run.exited) break;
      try {
        final check = _healthChecker(healthUri)
            .timeout(const Duration(seconds: 4));
        healthy = await _guard(
          run,
          Future.any<bool>([
            check,
            run.exitCompleter.future.then<bool>((_) => false),
          ]),
        );
      } on _StopSignal {
        return _finishStopped(run);
      } catch (_) {
        healthy = false;
      }
      if (healthy || run.exited) break;
      if (!DateTime.now().isBefore(deadline)) break;
      try {
        await _guard(
          run,
          Future<void>.delayed(const Duration(milliseconds: 500)),
        );
      } on _StopSignal {
        return _finishStopped(run);
      }
    }

    if (_disposed || !_active || run.stopping || !identical(_run, run)) {
      return _finishStopped(run);
    }
    if (run.exited || !healthy) {
      final keepRestart = _active && !_disposed;
      return _fail(
        run,
        run.exited ? 'process_exited' : 'health_check_failed',
        keepRestart: keepRestart,
      );
    }

    if (keepAlive) _backoffStep = 0;
    _consecutiveMonitorFailures = 0;
    _emit(
      TunnelState(
        status: TunnelStatus.online,
        mode: mode,
        publicUrl: publicUrl,
        localUrl: run.localUrl,
        restartCount: _restartCount,
      ),
    );
    _startMonitor(run, publicUrl);
    return _state;
  }

  Future<T> _guard<T>(_TunnelRun run, Future<T> future) {
    if (run.stopCompleter.isCompleted) {
      return Future<T>.error(const _StopSignal());
    }
    return Future.any<T>([
      future,
      run.stopCompleter.future.then<T>((_) => throw const _StopSignal()),
    ]);
  }

  Future<String> _waitForUrl(_TunnelRun run) {
    final completer = Completer<String>();
    void onExit() {
      if (!completer.isCompleted) {
        completer.completeError(TunnelException('process_exited_before_url'));
      }
    }

    unawaited(run.exitCompleter.future.then<void>((_) => onExit()));
    unawaited(
      run.urlCompleter.future.then<void>(
        (url) {
          if (!completer.isCompleted) completer.complete(url);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        },
      ),
    );
    return completer.future;
  }

  void _startMonitor(_TunnelRun run, String publicUrl) {
    _stopMonitor();
    final interval = monitorInterval;
    if (interval == null || interval <= Duration.zero) return;
    final healthUri = Uri.parse(
      '${_stripTrailingSlash(publicUrl)}/api/v1/health',
    );
    final threshold = monitorFailureThreshold < 1 ? 1 : monitorFailureThreshold;
    _monitorTimer = Timer.periodic(interval, (_) {
      if (_monitorInFlight ||
          _disposed ||
          !_active ||
          run.stopping ||
          !identical(_run, run)) {
        return;
      }
      _monitorInFlight = true;
      unawaited(
        _runMonitorProbe(run, healthUri, threshold).whenComplete(() {
          _monitorInFlight = false;
        }),
      );
    });
  }

  Future<void> _runMonitorProbe(
    _TunnelRun run,
    Uri healthUri,
    int threshold,
  ) async {
    bool healthy = false;
    try {
      healthy = await _healthChecker(healthUri)
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      healthy = false;
    }
    if (_disposed || !_active || run.stopping || !identical(_run, run)) {
      return;
    }
    if (healthy) {
      _consecutiveMonitorFailures = 0;
      return;
    }
    _consecutiveMonitorFailures++;
    if (_consecutiveMonitorFailures < threshold) return;
    _stopMonitor();
    _consecutiveMonitorFailures = 0;
    run.stopping = true;
    run.restartScheduled = true;
    final sub = run.outputSub;
    run.outputSub = null;
    if (sub != null) unawaited(sub.cancel());
    if (identical(_run, run)) _run = null;
    await _terminateRun(run);
    if (_disposed || !_active) return;
    _scheduleRestart(run, announceStarting: true);
  }

  void _stopMonitor() {
    _monitorTimer?.cancel();
    _monitorTimer = null;
    _consecutiveMonitorFailures = 0;
  }

  void _onProcessExit(_TunnelRun run, int code) {
    if (_disposed || !_active || run.stopping) return;
    if (!identical(_run, run)) return;
    _stopMonitor();
    run.exited = true;
    if (!run.exitCompleter.isCompleted) {
      run.exitCompleter.complete();
    }
    if (run.restartScheduled) return;
    run.restartScheduled = true;
    _scheduleRestart(run);
  }

  void _scheduleRestart(_TunnelRun run, {bool announceStarting = true}) {
    if (!_active || _disposed) return;
    _restartTimer?.cancel();
    if (announceStarting) {
      _emit(
        TunnelState(
          status: TunnelStatus.starting,
          mode: run.mode,
          localUrl: run.localUrl,
          message: 'reconnecting',
          restartCount: _restartCount,
        ),
      );
    }
    _restartTimer = Timer(_backoffDelay(), () {
      _restartTimer = null;
      if (!_active || _disposed) return;
      final mode = _lastMode;
      if (mode == null) return;
      _restartCount++;
      _backoffStep++;
      final sub = run.outputSub;
      run.outputSub = null;
      if (sub != null) unawaited(sub.cancel());
      if (identical(_run, run)) _run = null;
      unawaited(
        _launch(
          mode: mode,
          token: _lastToken,
          domain: _lastDomain,
          isRestart: true,
          protocol: _protocol,
        ).then<void>((_) {}, onError: (Object _) {}),
      );
    });
  }

  Duration _backoffDelay() {
    if (_restartBackoff.isEmpty) return Duration.zero;
    final index = _backoffStep >= _restartBackoff.length
        ? _restartBackoff.length - 1
        : _backoffStep;
    return _restartBackoff[index];
  }

  Future<void> _terminateRun(_TunnelRun run) async {
    final process = run.process;
    run.process = null;
    if (process == null) return;
    try {
      process.kill();
    } catch (_) {}
    try {
      await process.exitCode.timeout(
        const Duration(seconds: 3),
        onTimeout: () {
          try {
            process.kill();
          } catch (_) {}
          return -1;
        },
      );
    } catch (_) {}
  }

  Future<TunnelState> _fail(
    _TunnelRun run,
    String message, {
    bool keepRestart = false,
  }) async {
    if (_disposed || (!_active && !keepRestart)) {
      return _state;
    }
    _stopMonitor();
    run.stopping = true;
    if (!keepRestart) {
      _active = false;
      _restartTimer?.cancel();
      _restartTimer = null;
    }
    if (identical(_run, run)) _run = null;
    final sub = run.outputSub;
    run.outputSub = null;
    if (sub != null) unawaited(sub.cancel());
    await _terminateRun(run);
    _emit(
      TunnelState(
        status: TunnelStatus.error,
        mode: run.mode,
        localUrl: run.localUrl,
        message: message,
        restartCount: _restartCount,
      ),
    );
    if (keepRestart && _active && !_disposed) {
      run.restartScheduled = true;
      _scheduleRestart(run, announceStarting: false);
    }
    return _state;
  }

  Future<TunnelState> _finishStopped(_TunnelRun run) async {
    if (identical(_run, run)) _run = null;
    final sub = run.outputSub;
    run.outputSub = null;
    if (sub != null) unawaited(sub.cancel());
    await _terminateRun(run);
    return _state;
  }

  void _emit(TunnelState next) {
    _state = next.copyWith(updatedAt: DateTime.now());
    if (!_controller.isClosed) {
      _controller.add(_state);
    }
  }
}

class _StopSignal implements Exception {
  const _StopSignal();
}

class _TunnelRun {
  _TunnelRun({required this.mode, required this.localUrl});

  final TunnelMode mode;
  final String localUrl;
  TunnelProcess? process;
  StreamSubscription<String>? outputSub;
  final Completer<String> urlCompleter = Completer<String>();
  final Completer<void> exitCompleter = Completer<void>();
  final Completer<void> stopCompleter = Completer<void>();
  String? url;
  bool stopping = false;
  bool exited = false;
  bool restartScheduled = false;
}

class _IoProcess implements TunnelProcess {
  _IoProcess(this._process) {
    _listen(_process.stdout);
    _listen(_process.stderr);
  }

  final Process _process;
  final StreamController<String> _outputController = StreamController<String>();
  int _openStreams = 2;

  void _listen(Stream<List<int>> stream) {
    stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          _outputController.add,
          onError: (Object _) {},
          onDone: _onStreamDone,
          cancelOnError: false,
        );
  }

  void _onStreamDone() {
    _openStreams--;
    if (_openStreams <= 0 && !_outputController.isClosed) {
      unawaited(_outputController.close());
    }
  }

  @override
  Stream<String> get output => _outputController.stream;

  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  void kill() {
    try {
      _process.kill();
    } catch (_) {}
  }
}

Future<TunnelProcess> _defaultProcessStarter(
  String executable,
  List<String> arguments,
) async {
  final process = await Process.start(executable, arguments);
  return _IoProcess(process);
}

Future<bool> _defaultHealthChecker(Uri uri) async {
  // 1. Normal OS resolver path.
  if (await _probeHealth(uri)) return true;
  if (uri.scheme != 'https') return false;
  // 2. Fresh Quick Tunnel hostnames can hit a negative DNS cache in the local
  //    router/ISP resolver even though the tunnel is already reachable
  //    publicly. Fall back to DNS-over-HTTPS (A records) and connect to the
  //    resolved IP while still validating the TLS certificate/SNI for the
  //    original hostname.
  final ips = await _resolveViaDohA(uri.host);
  for (final ip in ips.take(2)) {
    if (await _probeHealth(uri, resolvedIp: ip)) return true;
  }
  return false;
}

Future<bool> _probeHealth(Uri uri, {String? resolvedIp}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    if (resolvedIp != null) {
      client.connectionFactory = (target, proxyHost, proxyPort) {
        final rawFuture = Socket.connect(
          resolvedIp,
          target.port,
          timeout: const Duration(seconds: 5),
        );
        final secureFuture = rawFuture.then<Socket>(
          (socket) => SecureSocket.secure(socket, host: target.host),
        );
        return Future<ConnectionTask<Socket>>.value(
          ConnectionTask.fromSocket<Socket>(secureFuture, () {
            rawFuture.then<void>((s) => s.destroy(), onError: (Object _) {});
          }),
        );
      };
    } else {
      client.findProxy = HttpClient.findProxyFromEnvironment;
    }
    final request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 5));
    final response = await request.close().timeout(const Duration(seconds: 5));
    await response.drain<void>();
    return response.statusCode == 200;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

Future<List<String>> _resolveViaDohA(String host) async {
  final endpoints = <Uri>[
    Uri.https('dns.google', '/resolve', {'name': host, 'type': 'A'}),
    Uri.https('cloudflare-dns.com', '/dns-query', {'name': host, 'type': 'A'}),
  ];
  for (final endpoint in endpoints) {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4)
      ..findProxy = HttpClient.findProxyFromEnvironment;
    try {
      final request = await client
          .getUrl(endpoint)
          .timeout(const Duration(seconds: 4));
      request.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) continue;
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['Status'] != 0) continue;
      final answers = decoded['Answer'];
      if (answers is! List) continue;
      final out = <String>[];
      for (final answer in answers) {
        if (answer is! Map || answer['type'] != 1) continue;
        final data = answer['data']?.toString().trim() ?? '';
        final addr = InternetAddress.tryParse(data);
        if (addr != null && addr.type == InternetAddressType.IPv4) {
          out.add(data);
        }
      }
      if (out.isNotEmpty) return out;
    } catch (_) {
      // Try the next DoH endpoint.
    } finally {
      client.close(force: true);
    }
  }
  return const <String>[];
}

String _stripTrailingSlash(String value) =>
    value.replaceFirst(RegExp(r'/+$'), '');

String _normalizeDomain(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return value;
  if (value.startsWith('http://')) {
    value = 'https://${value.substring('http://'.length)}';
  } else if (!value.startsWith('https://')) {
    value = 'https://$value';
  }
  return _stripTrailingSlash(value);
}

String? _extractUrl(TunnelMode mode, String line) {
  final RegExp pattern;
  if (mode == TunnelMode.quick) {
    pattern = RegExp(r'https://[a-zA-Z0-9-]+\.trycloudflare\.com');
  } else if (mode == TunnelMode.tailscale) {
    pattern = RegExp(r'https://[^\s"]+\.ts\.net');
  } else {
    return null;
  }
  final match = pattern.firstMatch(line);
  return match?.group(0);
}
