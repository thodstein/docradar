import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Resolves every writable application location.
///
/// In Portable mode (`portable.mode` next to the executable or `--portable`)
/// nothing is written outside `<exeDir>/data`: vault, SQLCipher database,
/// config, logs and temporary files all live there. In the regular mode the
/// application directory stays `<supportDir>/DocRadar` as before.
class AppPathsResolver {
  AppPathsResolver._({
    required this.portable,
    required this.executableDir,
    required this.dataDir,
    required this.vaultDir,
    required this.logsDir,
    required this.tempDir,
    required this.blobsDir,
    required this.configFile,
  });

  final bool portable;
  final Directory executableDir;
  final Directory dataDir;
  final Directory vaultDir;
  final Directory logsDir;
  final Directory tempDir;
  final Directory blobsDir;
  final File configFile;

  static AppPathsResolver? _active;

  /// Process-wide active resolver, used by helpers that need the isolated
  /// temporary folder (pickers, tray icon cache, backup staging).
  static AppPathsResolver? get active => _active;
  static set active(AppPathsResolver? value) => _active = value;

  static Directory get tempRoot {
    final resolver = _active;
    if (resolver != null) return resolver.tempDir;
    return Directory(Directory.systemTemp.path);
  }

  /// True when the current process runs in Portable mode.
  static bool get isPortable => _active?.portable ?? false;

  static const String portableMarkerName = 'portable.mode';
  static const String portableFlag = '--portable';

  static bool detectPortable({
    required String executablePath,
    List<String> args = const [],
    bool? markerExists,
  }) {
    if (args.contains(portableFlag)) return true;
    if (markerExists != null) return markerExists;
    final exeDir = p.dirname(executablePath);
    return File(p.join(exeDir, portableMarkerName)).existsSync();
  }

  /// Pure resolver (no platform channels) — convenient for unit tests.
  static AppPathsResolver resolve({
    required String executablePath,
    List<String> args = const [],
    Directory? standardSupportDir,
    bool? markerExists,
    Directory? portableDataOverride,
  }) {
    final exeDir = Directory(p.dirname(executablePath));
    final portable = detectPortable(
      executablePath: executablePath,
      args: args,
      markerExists: markerExists,
    );
    final Directory dataDir;
    final Directory tempDir;
    final Directory logsDir;
    final File configFile;
    if (portable) {
      dataDir = portableDataOverride ?? Directory(p.join(exeDir.path, 'data'));
      tempDir = Directory(p.join(dataDir.path, 'tmp'));
      logsDir = Directory(p.join(dataDir.path, 'logs'));
      configFile = File(p.join(dataDir.path, 'config.json'));
    } else {
      final support =
          standardSupportDir ??
          Directory(p.join(exeDir.path, '.docradar_support'));
      dataDir = Directory(p.join(support.path, 'DocRadar'));
      tempDir = Directory(p.join(dataDir.path, 'tmp'));
      logsDir = Directory(p.join(dataDir.path, 'logs'));
      configFile = File(p.join(dataDir.path, 'settings.json'));
    }
    final vaultDir = Directory(p.join(dataDir.path, 'vault'));
    return AppPathsResolver._(
      portable: portable,
      executableDir: exeDir,
      dataDir: dataDir,
      vaultDir: vaultDir,
      logsDir: logsDir,
      tempDir: tempDir,
      blobsDir: Directory(p.join(vaultDir.path, 'blobs')),
      configFile: configFile,
    );
  }

  /// Resolves paths for the running process. In Portable mode the standard
  /// support-directory channel is not touched at all.
  static Future<AppPathsResolver> forCurrentPlatform({
    List<String>? args,
    String? executablePath,
    bool? markerExists,
  }) async {
    final exe = executablePath ?? Platform.resolvedExecutable;
    final cli = args ?? Platform.executableArguments;
    if (detectPortable(
      executablePath: exe,
      args: cli,
      markerExists: markerExists,
    )) {
      final resolver = resolve(
        executablePath: exe,
        args: cli,
        markerExists: true,
      );
      _active = resolver;
      return resolver;
    }
    final support = await getApplicationSupportDirectory();
    final resolver = resolve(
      executablePath: exe,
      args: cli,
      standardSupportDir: support,
      markerExists: false,
    );
    _active = resolver;
    return resolver;
  }

  void ensureDirectories() {
    for (final dir in [dataDir, vaultDir, blobsDir, logsDir, tempDir]) {
      if (!dir.existsSync()) dir.createSync(recursive: true);
    }
  }
}

/// Minimal `--key=value` / `--flag` parser for CLI modes such as
/// `--setup-web-tunnel --mode=quick`.
class CliArgs {
  CliArgs(this.flags, this.values);

  final Set<String> flags;
  final Map<String, String> values;

  static CliArgs parse(List<String> args) {
    final flags = <String>{};
    final values = <String, String>{};
    for (final raw in args) {
      if (!raw.startsWith('--')) continue;
      final body = raw.substring(2);
      final eq = body.indexOf('=');
      if (eq < 0) {
        flags.add(body);
      } else {
        values[body.substring(0, eq)] = body.substring(eq + 1);
      }
    }
    return CliArgs(flags, values);
  }

  bool has(String flag) => flags.contains(flag) || values.containsKey(flag);
  String? operator [](String key) => values[key];
}
