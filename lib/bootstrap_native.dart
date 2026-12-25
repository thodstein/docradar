import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/app.dart';
import 'app/app_controller.dart';
import 'core/platform/app_paths_resolver.dart';
import 'core/tunnel/tunnel_state.dart';
import 'core/tunnel/web_tunnel_cli.dart';

/// Native (Windows/Android) bootstrap: Portable path resolution, optional
/// `--setup-web-tunnel` CLI mode and the regular Flutter application.
Future<void> runBootstrap(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  final combined = <String>[];
  for (final arg in [...args, ...Platform.executableArguments]) {
    if (arg.isNotEmpty && !combined.contains(arg)) combined.add(arg);
  }
  final resolver = await AppPathsResolver.forCurrentPlatform(args: combined);
  final cli = CliArgs.parse(combined);
  if (cli.has('setup-web-tunnel')) {
    await _runSetupWebTunnel(resolver, cli);
    return;
  }
  final controller = AppController(pathsResolver: resolver);
  runApp(DocRadarApp(controller: controller));
}

Future<void> _runSetupWebTunnel(AppPathsResolver resolver, CliArgs cli) async {
  Map<String, dynamic> result = {
    'status': 'error',
    'public_url': null,
    'local_url': null,
    'auth_pin': null,
    'verified_http_200': false,
  };
  AppController? controller;
  try {
    controller = AppController(pathsResolver: resolver);
    await controller.init();
    final password =
        (cli['password'] ??
                Platform.environment['DOCRADAR_MASTER_PASSWORD'] ??
                '')
            .toString();
    if (controller.vault.hasVault && !controller.isUnlocked) {
      if (password.isEmpty && controller.hasQuickStartKey) {
        controller.settings.webAccessEnabled = false;
        final ok = await controller.unlockWithQuickStart();
        if (!ok) result['error'] = 'unlock_failed';
      } else if (password.isEmpty) {
        result['error'] = 'vault_locked_password_required';
      } else {
        // The CLI starts the tunnel explicitly below; avoid a racing auto-start
        // from the persisted setting during unlock.
        controller.settings.webAccessEnabled = false;
        final ok = await controller.unlock(password);
        if (!ok) result['error'] = 'unlock_failed';
      }
    } else if (!controller.vault.hasVault) {
      if (cli.has('quickstart')) {
        final ok = await controller.quickStartVault(autoStartWebAccess: false);
        if (!ok) result['error'] = 'quickstart_failed';
      } else {
        result['error'] = 'vault_not_created';
      }
    }
    if (controller.isUnlocked) {
      final modeRaw = (cli['mode'] ?? 'quick').toString().toLowerCase();
      final mode = switch (modeRaw) {
        'named' => TunnelMode.named,
        'tailscale' => TunnelMode.tailscale,
        _ => TunnelMode.quick,
      };
      final err = await controller.startWebAccess(
        modeOverride: mode,
        tokenOverride:
            cli['token'] ?? Platform.environment['DOCRADAR_TUNNEL_TOKEN'],
        domainOverride:
            cli['domain'] ?? Platform.environment['DOCRADAR_TUNNEL_DOMAIN'],
        persistEnabled: false,
      );
      final state = controller.tunnelState;
      final pin = controller.ensureWebPin();
      result = WebTunnelCli.result(
        state: err == null
            ? state
            : TunnelState(status: TunnelStatus.error, message: err),
        localUrl: controller.webAccessLocalUrl,
        authPin: pin,
        error: err,
      );
    }
  } catch (e) {
    result['error'] = e.runtimeType.toString();
  }
  final encoded = const JsonEncoder.withIndent('  ').convert(result);
  stdout.writeln(encoded);
  try {
    resolver.ensureDirectories();
    // The console JSON contains auth_pin for the operator; the on-disk
    // handoff file omits the secret PIN so it does not persist in plaintext.
    final fileResult = Map<String, dynamic>.of(result)..remove('auth_pin');
    final outFile = File(
      '${resolver.dataDir.path}${Platform.pathSeparator}web_tunnel_setup.json',
    );
    await outFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(fileResult),
      flush: true,
    );
  } catch (_) {}
  if (result['status'] != 'online') {
    controller?.dispose();
    // The Flutter Windows runner stays in its message loop after main()
    // returns, so terminate explicitly for a failing CLI invocation.
    exit(1);
  }
  // Keep the embedded server and tunnel running until Ctrl+C / SIGTERM and
  // always stop the tunnel child process before exiting.
  final done = Completer<void>();
  final subs = <StreamSubscription<ProcessSignal>>[];
  try {
    subs.add(
      ProcessSignal.sigint.watch().listen((_) {
        if (!done.isCompleted) done.complete();
      }),
    );
    if (!Platform.isWindows) {
      subs.add(
        ProcessSignal.sigterm.watch().listen((_) {
          if (!done.isCompleted) done.complete();
        }),
      );
    }
  } catch (_) {}
  await done.future.timeout(const Duration(days: 3650), onTimeout: () {});
  for (final s in subs) {
    await s.cancel();
  }
  try {
    // Wait for the current tunnel/server shutdown to finish cleanly.
    await controller?.stopWebAccess(disableSetting: false);
  } catch (_) {}
  controller?.dispose();
}
