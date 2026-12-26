import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/app_version.dart';
import '../core/platform/app_paths_resolver.dart';
import 'release_service.dart';
import 'update_models.dart';

export 'update_models.dart';

/// Metadata extracted from an Android APK archive by the native host.
class ApkPackageInfo {
  const ApkPackageInfo({
    required this.packageName,
    required this.appPackageName,
    required this.versionName,
    required this.versionCode,
  });

  final String packageName;
  final String appPackageName;
  final String versionName;
  final int versionCode;
}

class _PackageInspection {
  const _PackageInspection({
    required this.ok,
    this.errorMessage,
    this.version,
    this.buildNumber,
  });

  final bool ok;
  final String? errorMessage;
  final String? version;
  final int? buildNumber;
}

/// Offline + online auto-updater.
///
/// Sources (checked in parallel, best verified version wins):
/// * local folder (`<appDir>/updates` or a user-chosen / synced folder);
///   supports both `docradar_update.json` + package AND direct `.zip`/`.apk`
///   packages without a manifest;
/// * configurable mirror (HTTPS base URL with `docradar_update.json` + package,
///   loopback HTTP allowed; a local/UNC path is also accepted);
/// * GitHub Releases (`thodstein/docradar`, `docradar_update.json` asset).
///
/// Every package is checked against platform/structure/version/size/SHA-256
/// before installation; Windows zips are validated against path traversal.
/// Network access happens only when the user checks for updates or has enabled
/// automatic online checks; metadata is public and no tokens are stored.
class UpdateService {
  UpdateService({
    String? platformKeyOverride,
    Future<String> Function(String apkPath)? androidInstaller,
    Future<ApkPackageInfo?> Function(String apkPath)? apkInspector,
    Future<bool> Function(UpdateCandidate candidate, Directory appDir, int pid)?
    windowsUpdater,
    void Function(int code)? exitApp,
    Future<String> Function(File file)? sha256File,
    List<int>? updatePublicKey,
    ReleaseService? releaseService,
    UpdateTransport? transport,
  }) : _platformKeyOverride = platformKeyOverride,
       _androidInstaller = androidInstaller,
       _apkInspector = apkInspector,
       _windowsUpdater = windowsUpdater,
       _exitApp = exitApp ?? exit,
       _sha256File = sha256File,
       _updatePublicKey = updatePublicKey,
       releaseService =
           releaseService ??
           ReleaseService(transport: transport ?? HttpUpdateTransport());

  static const MethodChannel _updaterChannel = MethodChannel(
    'ru.docradar/updater',
  );

  static const Map<String, String> _githubDownloadHeaders = {
    'accept': 'application/octet-stream',
    'x-github-api-version': '2022-11-28',
  };

  final String? _platformKeyOverride;
  final Future<String> Function(String apkPath)? _androidInstaller;
  final Future<ApkPackageInfo?> Function(String apkPath)? _apkInspector;
  final Future<bool> Function(
    UpdateCandidate candidate,
    Directory appDir,
    int pid,
  )?
  _windowsUpdater;
  final void Function(int code) _exitApp;
  final Future<String> Function(File file)? _sha256File;
  final List<int>? _updatePublicKey;
  final ReleaseService releaseService;

  /// Platform key used in `docradar_update.json`: `windows`, `android`,
  /// `linux`, `macos` (web is unsupported for auto-update).
  String get platformKey {
    if (_platformKeyOverride != null) return _platformKeyOverride;
    if (kIsWeb) return 'web';
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    if (Platform.isLinux) return 'linux';
    if (Platform.isMacOS) return 'macos';
    return Platform.operatingSystem;
  }

  static Directory defaultFolder(Directory appDir) =>
      Directory(p.join(appDir.path, 'updates'));

  /// Isolated folder for packages picked manually from disk/SAF. Cleaned up
  /// on lock/dispose.
  static Directory pickedFolder(Directory appDir) =>
      Directory(p.join(appDir.path, 'updates', '.picked'));

  /// Isolated folder for packages downloaded from GitHub/mirror. Cleaned up
  /// when a check fails or the vault locks.
  static Directory downloadFolder(Directory appDir) =>
      Directory(p.join(appDir.path, 'updates', '.downloads'));

  static Future<ApkPackageInfo?> _defaultApkInspector(String apkPath) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final raw = await _updaterChannel.invokeMapMethod<String, dynamic>(
        'inspectApk',
        apkPath,
      );
      if (raw == null) return null;
      return ApkPackageInfo(
        packageName: (raw['packageName'] ?? '').toString().trim(),
        appPackageName: (raw['appPackageName'] ?? '').toString().trim(),
        versionName: (raw['versionName'] ?? '').toString().trim(),
        versionCode: (raw['versionCode'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// Extracts `(version, buildNumber)` from filenames like
  /// `DocRadar-1.5.2+18.zip`, `docradar-1.5.2-b18.apk`, or `DocRadar_1.5.2.zip`.
  static (String?, int?) parseVersionFromFileName(String fileName) {
    final fullMatch = RegExp(
      r'(\d+\.\d+\.\d+)(?:[+\-_]b?(\d+))?',
      caseSensitive: false,
    ).firstMatch(fileName);
    if (fullMatch == null) return (null, null);
    final version = fullMatch.group(1);
    final build = fullMatch.group(2) == null
        ? null
        : int.tryParse(fullMatch.group(2)!);
    return (version, build);
  }

  /// Validates a Windows update ZIP (path traversal, presence of `docradar.exe`
  /// at root or inside a single wrapper folder) and reads `web_client/version.json`
  /// if present.
  static _PackageInspection inspectWindowsZip(
    Uint8List bytes,
    String fileName,
  ) {
    if (!isSafeUpdateZip(bytes)) {
      return const _PackageInspection(
        ok: false,
        errorMessage:
            'Архив обновления повреждён или содержит недопустимые пути.',
      );
    }
    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      var hasExe = false;
      String? version;
      int? build;
      for (final f in archive.files) {
        if (!f.isFile) continue;
        final norm = f.name.replaceAll('\\', '/').toLowerCase();
        final segs = norm.split('/').where((s) => s.isNotEmpty).toList();
        if (segs.isEmpty) continue;
        if ((segs.length == 1 || segs.length == 2) &&
            segs.last == 'docradar.exe') {
          hasExe = true;
        }
        if ((segs.length == 2 || segs.length == 3) &&
            segs[segs.length - 2] == 'web_client' &&
            segs.last == 'version.json') {
          try {
            final raw = utf8.decode(f.content as List<int>);
            final decoded = jsonDecode(raw);
            if (decoded is Map) {
              final appName = (decoded['app_name'] ?? '')
                  .toString()
                  .trim()
                  .toLowerCase();
              if (appName.isNotEmpty && appName != 'docradar') {
                return const _PackageInspection(
                  ok: false,
                  errorMessage: 'Архив принадлежит другому приложению.',
                );
              }
              final v = (decoded['version'] ?? '').toString().trim();
              final bRaw = decoded['build_number'];
              final b = bRaw is num
                  ? bRaw.toInt()
                  : int.tryParse(bRaw?.toString() ?? '');
              if (v.isNotEmpty &&
                  RegExp(r'^\d+(\.\d+){1,3}$').hasMatch(v)) {
                version = v;
              }
              if (b != null && b > 0) build = b;
            }
          } catch (_) {}
        }
      }
      if (!hasExe) {
        return const _PackageInspection(
          ok: false,
          errorMessage:
              'В архиве не найден файл docradar.exe (это не пакет обновления DocRadar для Windows).',
        );
      }
      if (version == null) {
        final parsed = parseVersionFromFileName(fileName);
        version = parsed.$1;
        build ??= parsed.$2;
      }
      return _PackageInspection(ok: true, version: version, buildNumber: build);
    } catch (_) {
      return const _PackageInspection(
        ok: false,
        errorMessage: 'Не удалось прочитать ZIP-архив обновления.',
      );
    }
  }

  /// Validates an Android APK archive (`AndroidManifest.xml` presence + optional
  /// host `PackageManager` inspection to verify matching packageName & version).
  Future<_PackageInspection> inspectAndroidApk(
    File file,
    Uint8List bytes,
    String fileName,
  ) async {
    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: false);
      final hasManifest = archive.files.any(
        (f) =>
            f.isFile &&
            f.name.replaceAll('\\', '/').toLowerCase() == 'androidmanifest.xml',
      );
      if (!hasManifest) {
        return const _PackageInspection(
          ok: false,
          errorMessage: 'Выбранный файл не является корректным Android APK.',
        );
      }
    } catch (_) {
      return const _PackageInspection(
        ok: false,
        errorMessage: 'Файл APK повреждён или не является архивом.',
      );
    }
    final inspector = _apkInspector ?? _defaultApkInspector;
    final info = await inspector(file.path);
    if (info != null) {
      if (info.packageName.isNotEmpty &&
          info.appPackageName.isNotEmpty &&
          info.packageName != info.appPackageName) {
        return _PackageInspection(
          ok: false,
          errorMessage:
              'APK принадлежит другому приложению (${info.packageName}), а не DocRadar.',
        );
      }
      final ver = info.versionName.trim().isNotEmpty
          ? info.versionName.trim()
          : null;
      final code = info.versionCode > 0 ? info.versionCode : null;
      return _PackageInspection(ok: true, version: ver, buildNumber: code);
    }
    final parsed = parseVersionFromFileName(fileName);
    return _PackageInspection(
      ok: true,
      version: parsed.$1,
      buildNumber: parsed.$2,
    );
  }

  /// Inspects a single local `.zip` (Windows) or `.apk` (Android) package
  /// without requiring `docradar_update.json`. Verifies structure, computes
  /// SHA-256 and returns an [UpdateCandidate] with `hasManifest: false`.
  Future<UpdateCheckResult> inspectPackageFile(
    File file, {
    String source = 'local',
    String? sourceLabel,
    bool allowSameOrOlder = false,
  }) async {
    final label = sourceLabel ?? 'Локальный файл (без манифеста)';
    try {
      if (!file.existsSync()) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.missingFile,
          source: source,
          sourceLabel: label,
          message: 'Файл обновления не найден: ${file.path}',
        );
      }
      final fileName = p.basename(file.path);
      final lower = fileName.toLowerCase();
      final key = platformKey;
      final expectedExt = key == 'android' ? '.apk' : '.zip';
      if (key != 'windows' && key != 'android') {
        return UpdateCheckResult(
          status: UpdateCheckStatus.unsupportedPlatform,
          source: source,
          sourceLabel: label,
          message:
              'Локальная установка не поддерживается на платформе «$key».',
        );
      }
      if (!lower.endsWith(expectedExt)) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.unsupportedPlatform,
          source: source,
          sourceLabel: label,
          message:
              'Ожидается файл $expectedExt для платформы «$key», выбран $fileName.',
        );
      }
      final size = await file.length();
      if (size <= 0 || size > maxUpdateFileBytes) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.sizeMismatch,
          source: source,
          sourceLabel: label,
          message: 'Недопустимый размер файла $fileName ($size байт).',
        );
      }
      final bytes = await file.readAsBytes();
      final inspection = key == 'windows'
          ? await Isolate.run(() => inspectWindowsZip(bytes, fileName))
          : await inspectAndroidApk(file, bytes, fileName);
      if (!inspection.ok) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.invalidManifest,
          source: source,
          sourceLabel: label,
          message: inspection.errorMessage ?? 'Некорректный пакет обновления.',
        );
      }
      final version = inspection.version;
      final build = inspection.buildNumber;
      if (version != null &&
          !allowSameOrOlder &&
          !isNewerAppVersion(
            candidateVersion: version,
            candidateBuild: build ?? 0,
          )) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          latestVersion: version,
          latestBuild: build,
          source: source,
          sourceLabel: label,
          message:
              'В папке найден пакет $version${build != null ? ' (сборка $build)' : ''}, но уже установлена актуальная версия $appVersionName ($appVersionCode).',
        );
      }
      final hash = await _hashFile(file);
      final safeName = UpdateFileSpec.isSafeFileName(fileName)
          ? fileName
          : 'local_update$expectedExt';
      final spec = UpdateFileSpec(
        fileName: safeName,
        sha256: hash,
        sizeBytes: size,
      );
      final displayVersion = version ?? 'локальный пакет';
      final displayBuild = build ?? appVersionCode;
      final manifest = UpdateManifest(
        version: displayVersion,
        buildNumber: displayBuild,
        files: {key: spec},
        notes:
            'Локальный пакет без docradar_update.json (структура и SHA-256 проверены).',
      );
      return UpdateCheckResult(
        status: UpdateCheckStatus.updateAvailable,
        latestVersion: version,
        latestBuild: build,
        source: source,
        sourceLabel: label,
        candidate: UpdateCandidate(
          manifest: manifest,
          spec: spec,
          file: file,
          platformKey: key,
          source: source,
          sourceLabel: label,
          hasManifest: false,
        ),
        message: version != null
            ? 'Найден локальный пакет $version${build != null ? ' (сборка $build)' : ''} (без манифеста, структура и SHA-256 проверены).'
            : 'Найден локальный пакет $fileName (без манифеста, структура и SHA-256 проверены).',
      );
    } catch (e) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.error,
        source: source,
        sourceLabel: label,
        message: 'Ошибка проверки файла обновления: $e',
      );
    }
  }

  static int _packagePreferenceRank(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.contains('windows-x64-release') || lower.contains('universal')) {
      return 0;
    }
    if (lower.contains('portable')) return 1;
    if (lower.contains('debug')) return 3;
    return 2;
  }

  Future<UpdateCheckResult?> _scanDirectPackages(
    Directory folder, {
    required String source,
    required String label,
  }) async {
    final key = platformKey;
    if (key != 'windows' && key != 'android') return null;
    final ext = key == 'android' ? '.apk' : '.zip';
    final files = <File>[];
    try {
      for (final entity in folder.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;
        if (!name.toLowerCase().endsWith(ext)) continue;
        files.add(entity);
      }
    } catch (_) {
      return null;
    }
    if (files.isEmpty) return null;
    final valid = <(UpdateCheckResult, DateTime)>[];
    UpdateCheckResult? firstError;
    for (final f in files) {
      final res = await inspectPackageFile(
        f,
        source: source,
        sourceLabel: '$label (без манифеста)',
        allowSameOrOlder: true,
      );
      if (res.hasUpdate) {
        DateTime modified = DateTime.fromMillisecondsSinceEpoch(0);
        try {
          modified = f.statSync().modified;
        } catch (_) {}
        valid.add((res, modified));
      } else {
        firstError ??= res;
      }
    }
    if (valid.isEmpty) return firstError;
    valid.sort((a, b) {
      final va = a.$1.latestVersion;
      final vb = b.$1.latestVersion;
      if (va != null && vb != null) {
        final cmp = _compareVersionNames(va, vb);
        if (cmp != 0) return -cmp;
        final ba = a.$1.latestBuild ?? 0;
        final bb = b.$1.latestBuild ?? 0;
        if (ba != bb) return bb.compareTo(ba);
      } else if (va != null && vb == null) {
        return -1;
      } else if (va == null && vb != null) {
        return 1;
      }
      final modCmp = b.$2.compareTo(a.$2);
      if (modCmp != 0) return modCmp;
      return _packagePreferenceRank(
        a.$1.candidate!.spec.fileName,
      ).compareTo(_packagePreferenceRank(b.$1.candidate!.spec.fileName));
    });
    final best = valid.first.$1;
    final bestVer = best.latestVersion;
    final bestBuild = best.latestBuild;
    if (bestVer != null &&
        !isNewerAppVersion(
          candidateVersion: bestVer,
          candidateBuild: bestBuild ?? 0,
        )) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.upToDate,
        latestVersion: bestVer,
        latestBuild: bestBuild,
        source: source,
        sourceLabel: '$label (без манифеста)',
        message:
            'В папке найден пакет $bestVer${bestBuild != null ? ' (сборка $bestBuild)' : ''}, но уже установлена актуальная версия $appVersionName ($appVersionCode).',
      );
    }
    return best;
  }

  Future<String> _hashFile(File file) async {
    final fn = _sha256File;
    if (fn != null) return (await fn(file)).toLowerCase();
    final path = file.path;
    return Isolate.run(() async {
      final digest = await sha256.bind(File(path).openRead()).first;
      return digest.toString();
    });
  }

  static String _sourceLabel(String source) => switch (source) {
    'github' => 'GitHub Releases',
    'mirror' => 'Зеркало',
    'local' => 'Локальная папка',
    _ => source,
  };

  /// Checks [folder] for `docradar_update.json` and the package for this
  /// platform. Verifies version > current, file name safety, exact byte size
  /// and SHA-256. Never throws.
  Future<UpdateCheckResult> checkFolder(
    Directory folder, {
    String source = 'local',
    String? sourceLabel,
    bool allowDirectPackage = false,
  }) async {
    try {
      final label = sourceLabel ?? _sourceLabel(source);
      final cleanPath = normalizeUpdatePath(folder.path);
      if (allowDirectPackage && File(cleanPath).existsSync()) {
        return await inspectPackageFile(
          File(cleanPath),
          source: source,
          sourceLabel: sourceLabel ?? 'Локальный файл (без манифеста)',
          allowSameOrOlder: true,
        );
      }
      final dir = Directory(cleanPath);
      if (!dir.existsSync()) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.noManifest,
          message: 'Папка обновлений не найдена: $cleanPath',
          source: source,
          sourceLabel: label,
        );
      }
      final manifestFile = File(p.join(dir.path, updateManifestFileName));
      if (!manifestFile.existsSync()) {
        if (allowDirectPackage) {
          final direct = await _scanDirectPackages(
            dir,
            source: source,
            label: label,
          );
          if (direct != null) return direct;
        }
        final ext = platformKey == 'android' ? '.apk' : '.zip';
        return UpdateCheckResult(
          status: UpdateCheckStatus.noManifest,
          message: allowDirectPackage
              ? 'В папке обновлений нет файла $updateManifestFileName и подходящих пакетов ($ext).'
              : 'В папке обновлений нет файла $updateManifestFileName.',
          source: source,
          sourceLabel: label,
        );
      }
      if (await manifestFile.length() > 256 * 1024) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.invalidManifest,
          source: source,
          sourceLabel: label,
          message: 'Файл $updateManifestFileName слишком большой.',
        );
      }
      final manifest = UpdateManifest.tryParse(
        manifestFile.readAsStringSync(encoding: utf8),
      );
      if (manifest == null) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.invalidManifest,
          source: source,
          sourceLabel: label,
          message:
              'Файл $updateManifestFileName повреждён или имеет неподдерживаемый формат.',
        );
      }
      final pubKey = _updatePublicKey;
      if (pubKey != null && manifest.ed25519Signature != null) {
        final sigOk = await UpdateSignatureVerifier.verifyManifest(
          manifest,
          publicKeyBytes: pubKey,
        );
        if (!sigOk) {
          return UpdateCheckResult(
            status: UpdateCheckStatus.invalidManifest,
            source: source,
            sourceLabel: label,
            message:
                'Неверная цифровая подпись Ed25519 манифеста $updateManifestFileName.',
          );
        }
      }
      final key = platformKey;
      final spec = manifest.files[key];
      if (spec == null) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.unsupportedPlatform,
          latestVersion: manifest.version,
          latestBuild: manifest.buildNumber,
          source: source,
          sourceLabel: label,
          message:
              'В обновлении ${manifest.version} нет файла для платформы «$key».',
        );
      }
      if (!isNewerAppVersion(
        candidateVersion: manifest.version,
        candidateBuild: manifest.buildNumber,
      )) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          latestVersion: manifest.version,
          latestBuild: manifest.buildNumber,
          source: source,
          sourceLabel: label,
          message:
              'Установлена актуальная версия $appVersionName ($appVersionCode).',
        );
      }
      final file = File(p.join(dir.path, spec.fileName));
      if (!file.existsSync()) {
        if (allowDirectPackage) {
          final direct = await _scanDirectPackages(
            dir,
            source: source,
            label: label,
          );
          if (direct != null &&
              (direct.hasUpdate ||
                  direct.status == UpdateCheckStatus.upToDate)) {
            return direct;
          }
        }
        return UpdateCheckResult(
          status: UpdateCheckStatus.missingFile,
          latestVersion: manifest.version,
          latestBuild: manifest.buildNumber,
          source: source,
          sourceLabel: label,
          message:
              'Не найден файл обновления ${spec.fileName} в папке ${dir.path}.',
        );
      }
      final size = await file.length();
      if (size <= 0 || (spec.sizeBytes > 0 && size != spec.sizeBytes)) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.sizeMismatch,
          latestVersion: manifest.version,
          latestBuild: manifest.buildNumber,
          source: source,
          sourceLabel: label,
          message:
              'Размер файла ${spec.fileName} не совпадает с манифестом (ожидалось ${spec.sizeBytes}, получено $size байт).',
        );
      }
      final hash = await _hashFile(file);
      if (hash != spec.sha256) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.hashMismatch,
          latestVersion: manifest.version,
          latestBuild: manifest.buildNumber,
          source: source,
          sourceLabel: label,
          message:
              'SHA-256 файла ${spec.fileName} не совпадает с манифестом. Обновление отклонено.',
        );
      }
      return UpdateCheckResult(
        status: UpdateCheckStatus.updateAvailable,
        latestVersion: manifest.version,
        latestBuild: manifest.buildNumber,
        source: source,
        sourceLabel: label,
        candidate: UpdateCandidate(
          manifest: manifest,
          spec: spec,
          file: file,
          platformKey: key,
          source: source,
          sourceLabel: label,
        ),
        message:
            'Доступно обновление ${manifest.version} (сборка ${manifest.buildNumber}).',
      );
    } catch (e) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.error,
        message: 'Ошибка проверки обновлений: $e',
        source: source,
        sourceLabel: sourceLabel ?? _sourceLabel(source),
      );
    }
  }

  /// Checks local folder + optional mirror (URL or folder) + GitHub Releases,
  /// picks the newest verified update and downloads it with progress.
  ///
  /// Never throws. Fallback works in both directions: if GitHub is blocked or
  /// rate-limited the mirror/local source is used; if a mirror package is
  /// corrupted the next source is tried.
  Future<UpdateCheckResult> checkSources({
    required Directory localFolder,
    String? mirrorSource,
    bool includeLocal = true,
    bool includeMirror = true,
    bool includeGitHub = true,
    Directory? downloadDir,
    void Function(UpdateProgress progress)? onProgress,
    void Function(ReleaseSnapshot snapshot)? onReleases,
  }) async {
    final attempts = <UpdateSourceAttempt>[];
    final pending = <_PendingUpdate>[];
    final key = platformKey;
    final mirror = (mirrorSource ?? '').trim();
    final primarySource = _primarySource(
      includeGitHub: includeGitHub,
      mirrorConfigured: includeMirror && mirror.isNotEmpty,
    );

    void report(
      String stage,
      String message, {
      String? source,
      int received = 0,
      int? total,
    }) {
      onProgress?.call(
        UpdateProgress(
          stage: stage,
          message: message,
          source: source,
          receivedBytes: received,
          totalBytes: total,
        ),
      );
    }

    void addAttempt(
      String source,
      String label,
      UpdateCheckStatus status,
      String message, {
      String? version,
      int? build,
    }) {
      attempts.add(
        UpdateSourceAttempt(
          source: source,
          label: label,
          status: status,
          message: message,
          version: version,
          buildNumber: build,
        ),
      );
    }

    // --- 1. Local folder -----------------------------------------------------
    if (includeLocal) {
      report(
        'checking',
        'Проверка локальной папки обновлений…',
        source: 'local',
      );
      final res = await checkFolder(localFolder, allowDirectPackage: true);
      addAttempt(
        'local',
        _sourceLabel('local'),
        res.status,
        res.message,
        version: res.latestVersion,
        build: res.latestBuild,
      );
      if (res.hasUpdate && res.candidate != null) {
        pending.add(
          _PendingUpdate(
            source: 'local',
            label: _sourceLabel('local'),
            manifest: res.candidate!.manifest,
            spec: res.candidate!.spec,
            localFile: res.candidate!.file,
            platformKey: key,
            priority: 0,
            hasManifest: res.candidate!.hasManifest,
          ),
        );
      }
    }

    // --- 2. Mirror -----------------------------------------------------------
    if (includeMirror && mirror.isNotEmpty) {
      final parsed = Uri.tryParse(mirror);
      final isHttp =
          parsed != null &&
          (parsed.scheme == 'http' || parsed.scheme == 'https');
      if (!isHttp) {
        // Local / UNC / mounted folder mirror.
        report('checking', 'Проверка зеркала (папка)…', source: 'mirror');
        final res = await checkFolder(
          Directory(mirror),
          source: 'mirror',
          sourceLabel: _sourceLabel('mirror'),
          allowDirectPackage: true,
        );
        addAttempt(
          'mirror',
          _sourceLabel('mirror'),
          res.status,
          res.message,
          version: res.latestVersion,
          build: res.latestBuild,
        );
        if (res.hasUpdate && res.candidate != null) {
          pending.add(
            _PendingUpdate(
              source: 'mirror',
              label: _sourceLabel('mirror'),
              manifest: res.candidate!.manifest,
              spec: res.candidate!.spec,
              localFile: res.candidate!.file,
              platformKey: key,
              priority: 1,
              hasManifest: res.candidate!.hasManifest,
            ),
          );
        }
      } else {
        report('manifest', 'Запрос манифеста зеркала…', source: 'mirror');
        await _checkMirrorUrl(
          mirrorUri: parsed,
          platformKey: key,
          pending: pending,
          attempts: attempts,
          addAttempt: addAttempt,
        );
      }
    }

    // --- 3. GitHub Releases --------------------------------------------------
    if (includeGitHub) {
      report('manifest', 'Запрос релизов GitHub…', source: 'github');
      final fetch = await releaseService.fetchReleases();
      final snapshot = fetch.snapshot;
      if (snapshot != null) {
        onReleases?.call(snapshot);
        final manifest = snapshot.latestManifest;
        if (manifest == null) {
          addAttempt(
            'github',
            _sourceLabel('github'),
            UpdateCheckStatus.invalidManifest,
            snapshot.manifestError ??
                'В релизах GitHub не найден корректный $updateManifestFileName.',
          );
        } else {
          final spec = manifest.files[key];
          if (spec == null) {
            addAttempt(
              'github',
              _sourceLabel('github'),
              UpdateCheckStatus.unsupportedPlatform,
              'В обновлении ${manifest.version} нет файла для платформы «$key».',
              version: manifest.version,
              build: manifest.buildNumber,
            );
          } else if (!isNewerAppVersion(
            candidateVersion: manifest.version,
            candidateBuild: manifest.buildNumber,
          )) {
            addAttempt(
              'github',
              _sourceLabel('github'),
              UpdateCheckStatus.upToDate,
              'Установлена актуальная версия $appVersionName ($appVersionCode).',
              version: manifest.version,
              build: manifest.buildNumber,
            );
          } else {
            final release = snapshot.latestManifestRelease;
            final asset = release?.assetNamed(spec.fileName);
            final assetUri = asset == null
                ? null
                : Uri.tryParse(asset.downloadUrl);
            if (release == null ||
                asset == null ||
                assetUri == null ||
                !UpdateUrlPolicy.isValidGitHubAssetUrl(
                  assetUri,
                  releaseService.repo,
                  asset.name,
                )) {
              addAttempt(
                'github',
                _sourceLabel('github'),
                UpdateCheckStatus.missingFile,
                'В релизе ${snapshot.latestManifestTag ?? ''} нет безопасной ссылки на ${spec.fileName}.',
                version: manifest.version,
                build: manifest.buildNumber,
              );
            } else {
              addAttempt(
                'github',
                _sourceLabel('github'),
                UpdateCheckStatus.updateAvailable,
                'Доступно обновление ${manifest.version} (сборка ${manifest.buildNumber}).',
                version: manifest.version,
                build: manifest.buildNumber,
              );
              pending.add(
                _PendingUpdate(
                  source: 'github',
                  label: _sourceLabel('github'),
                  manifest: manifest,
                  spec: spec,
                  platformKey: key,
                  priority: 2,
                  download: (target, onProgress) async {
                    final maxBytes =
                        spec.sizeBytes > 0 &&
                            spec.sizeBytes <= maxUpdatePackageBytes
                        ? spec.sizeBytes
                        : maxUpdatePackageBytes;
                    final total = spec.sizeBytes > 0
                        ? (spec.sizeBytes <= maxUpdatePackageBytes
                              ? spec.sizeBytes
                              : maxUpdatePackageBytes)
                        : (asset.sizeBytes > 0 &&
                                  asset.sizeBytes <= maxUpdatePackageBytes
                              ? asset.sizeBytes
                              : null);
                    final received = await releaseService.transport.download(
                      assetUri,
                      target,
                      headers: _githubDownloadHeaders,
                      maxBytes: maxBytes,
                      expectedTotal: total,
                      onProgress: onProgress,
                      timeout: const Duration(seconds: 30),
                    );
                    if (asset.sizeBytes > 0 && received != asset.sizeBytes) {
                      throw _UpdateSourceFailure(
                        UpdateCheckStatus.sizeMismatch,
                        'Размер скачанного файла не совпадает с данными GitHub.',
                      );
                    }
                    return received;
                  },
                ),
              );
            }
          }
        }
      } else {
        addAttempt(
          'github',
          _sourceLabel('github'),
          UpdateCheckStatus.error,
          fetch.error ?? 'Не удалось получить релизы GitHub.',
        );
      }
    }

    // --- 4. Pick the newest candidate and download/verify --------------------
    pending.sort(_comparePending);
    final dir =
        downloadDir ??
        Directory(
          p.join(Directory.systemTemp.path, 'docradar_update_download'),
        );
    final failures = <UpdateSourceAttempt>[];

    for (final item in pending) {
      try {
        File file;
        if (item.localFile != null) {
          file = item.localFile!;
        } else {
          final target = File(p.join(dir.path, item.spec.fileName));
          dir.createSync(recursive: true);
          if (target.existsSync()) target.deleteSync();
          report(
            'downloading',
            'Загрузка ${item.spec.fileName} (${item.label})…',
            source: item.source,
            total: item.spec.sizeBytes > 0 ? item.spec.sizeBytes : null,
          );
          final received = await item.download!(target, (got, total) {
            report(
              'downloading',
              'Загрузка ${item.spec.fileName} (${item.label})…',
              source: item.source,
              received: got,
              total:
                  total ??
                  (item.spec.sizeBytes > 0 ? item.spec.sizeBytes : null),
            );
          });
          report(
            'verifying',
            'Проверка размера и SHA-256…',
            source: item.source,
            received: received,
            total: received,
          );
          final size = await target.length();
          if (size <= 0 ||
              (item.spec.sizeBytes > 0 && size != item.spec.sizeBytes)) {
            try {
              target.deleteSync();
            } catch (_) {}
            throw _UpdateSourceFailure(
              UpdateCheckStatus.sizeMismatch,
              'Размер ${item.spec.fileName} не совпадает с манифестом (ожидалось ${item.spec.sizeBytes}, получено $size байт).',
            );
          }
          final hash = await _hashFile(target);
          if (hash != item.spec.sha256) {
            try {
              target.deleteSync();
            } catch (_) {}
            throw _UpdateSourceFailure(
              UpdateCheckStatus.hashMismatch,
              'SHA-256 файла ${item.spec.fileName} не совпадает с манифестом. Обновление отклонено.',
            );
          }
          file = target;
        }
        // Successful source replaces its tentative attempt.
        _replaceAttempt(
          attempts,
          UpdateSourceAttempt(
            source: item.source,
            label: item.label,
            status: UpdateCheckStatus.updateAvailable,
            message:
                'Доступно обновление ${item.manifest.version} (сборка ${item.manifest.buildNumber}).',
            version: item.manifest.version,
            buildNumber: item.manifest.buildNumber,
          ),
        );
        final usedFallback = item.source != primarySource;
        report(
          'done',
          'Обновление ${item.manifest.version} готово к установке.',
          source: item.source,
          received: item.spec.sizeBytes > 0 ? item.spec.sizeBytes : 0,
          total: item.spec.sizeBytes > 0 ? item.spec.sizeBytes : null,
        );
        return UpdateCheckResult(
          status: UpdateCheckStatus.updateAvailable,
          message:
              'Доступно обновление ${item.manifest.version} (сборка ${item.manifest.buildNumber}) — ${item.label}.'
              '${usedFallback ? ' Использован резервный источник.' : ''}',
          latestVersion: item.manifest.version,
          latestBuild: item.manifest.buildNumber,
          source: item.source,
          sourceLabel: item.label,
          attempts: List<UpdateSourceAttempt>.unmodifiable(attempts),
          usedFallback: usedFallback,
          candidate: UpdateCandidate(
            manifest: item.manifest,
            spec: item.spec,
            file: file,
            platformKey: item.platformKey,
            source: item.source,
            sourceLabel: item.label,
            hasManifest: item.hasManifest,
          ),
        );
      } on _UpdateSourceFailure catch (e) {
        final failed = UpdateSourceAttempt(
          source: item.source,
          label: item.label,
          status: e.status,
          message: e.message,
          version: item.manifest.version,
          buildNumber: item.manifest.buildNumber,
        );
        failures.add(failed);
        _replaceAttempt(attempts, failed);
        try {
          final target = File(p.join(dir.path, item.spec.fileName));
          if (target.existsSync()) target.deleteSync();
        } catch (_) {}
      } catch (e) {
        final friendly = HttpUpdateTransport.friendlyError(e);
        final lower = friendly.toLowerCase();
        final status = lower.contains('размер')
            ? UpdateCheckStatus.sizeMismatch
            : lower.contains('sha-256')
            ? UpdateCheckStatus.hashMismatch
            : UpdateCheckStatus.error;
        final failed = UpdateSourceAttempt(
          source: item.source,
          label: item.label,
          status: status,
          message: friendly,
          version: item.manifest.version,
          buildNumber: item.manifest.buildNumber,
        );
        failures.add(failed);
        _replaceAttempt(attempts, failed);
        try {
          final target = File(p.join(dir.path, item.spec.fileName));
          if (target.existsSync()) target.deleteSync();
        } catch (_) {}
      }
    }

    // --- 5. No usable update: report up-to-date or a combined failure --------
    // A newer manifest that failed verification/download must not be hidden by
    // another source that merely reports "up to date".
    final newerFailures = attempts
        .where(
          (a) =>
              a.failed &&
              a.version != null &&
              isNewerAppVersion(
                candidateVersion: a.version!,
                candidateBuild: a.buildNumber ?? 0,
              ),
        )
        .toList();
    if (newerFailures.isNotEmpty) {
      final failed = newerFailures.first;
      final detail = _combineFailures(newerFailures);
      final message =
          'Найдено обновление ${failed.version} (сборка ${failed.buildNumber}), но не удалось его получить: $detail';
      report('done', message, source: failed.source);
      return UpdateCheckResult(
        status: failed.status,
        latestVersion: failed.version,
        latestBuild: failed.buildNumber,
        source: failed.source,
        sourceLabel: failed.label,
        attempts: List<UpdateSourceAttempt>.unmodifiable(attempts),
        message: message,
      );
    }
    final ok = attempts
        .where((a) => a.status == UpdateCheckStatus.upToDate)
        .toList();
    if (ok.isNotEmpty) {
      final best = _preferSource(ok);
      final usedFallback = best.source != primarySource;
      final anyFailed = attempts.any((a) => a.failed);
      report(
        'done',
        'Установлена актуальная версия $appVersionName ($appVersionCode).',
        source: best.source,
      );
      return UpdateCheckResult(
        status: UpdateCheckStatus.upToDate,
        latestVersion: best.version,
        latestBuild: best.buildNumber,
        source: best.source,
        sourceLabel: best.label,
        attempts: List<UpdateSourceAttempt>.unmodifiable(attempts),
        usedFallback: usedFallback,
        message:
            'Установлена актуальная версия $appVersionName ($appVersionCode)'
            '${usedFallback ? ' — источник: ${best.label}' : ''}'
            '${anyFailed ? ' (часть источников недоступна)' : ''}.',
      );
    }

    final failedAttempts = attempts.where((a) => a.failed).toList();
    if (failedAttempts.isEmpty) {
      final onlyNoManifest =
          attempts.isNotEmpty &&
          attempts.every((a) => a.status == UpdateCheckStatus.noManifest);
      return UpdateCheckResult(
        status: onlyNoManifest || attempts.isEmpty
            ? UpdateCheckStatus.noManifest
            : attempts.first.status,
        source: attempts.isEmpty ? null : attempts.first.source,
        sourceLabel: attempts.isEmpty ? null : attempts.first.label,
        attempts: List<UpdateSourceAttempt>.unmodifiable(attempts),
        message: attempts.isEmpty
            ? 'Источники обновлений не выбраны.'
            : (onlyNoManifest
                  ? 'Манифест обновлений не найден ни в одном источнике.'
                  : attempts.first.message),
      );
    }
    final combined = _combineFailures(failedAttempts);
    final primary = failedAttempts.firstWhere(
      (a) => a.source == primarySource,
      orElse: () => failedAttempts.first,
    );
    report('done', combined, source: primary.source);
    return UpdateCheckResult(
      status: primary.status,
      source: primary.source,
      sourceLabel: primary.label,
      attempts: List<UpdateSourceAttempt>.unmodifiable(attempts),
      message: combined,
    );
  }

  Future<void> _checkMirrorUrl({
    required Uri mirrorUri,
    required String platformKey,
    required List<_PendingUpdate> pending,
    required List<UpdateSourceAttempt> attempts,
    required void Function(
      String source,
      String label,
      UpdateCheckStatus status,
      String message, {
      String? version,
      int? build,
    })
    addAttempt,
  }) async {
    const label = 'Зеркало';
    try {
      if (!UpdateUrlPolicy.isValidUpdateUrl(mirrorUri)) {
        addAttempt(
          'mirror',
          label,
          UpdateCheckStatus.error,
          'Зеркало должно использовать HTTPS (HTTP допустим только для localhost).',
        );
        return;
      }
      final isManifestUrl = mirrorUri.path.toLowerCase().endsWith('.json');
      final Uri manifestUri;
      if (isManifestUrl) {
        manifestUri = mirrorUri;
      } else {
        final basePath = mirrorUri.path.endsWith('/')
            ? mirrorUri.path
            : '${mirrorUri.path}/';
        manifestUri = mirrorUri.replace(
          path: '${basePath}$updateManifestFileName',
        );
      }
      if (!UpdateUrlPolicy.isValidUpdateUrl(manifestUri)) {
        addAttempt(
          'mirror',
          label,
          UpdateCheckStatus.error,
          'Недопустимый адрес манифеста зеркала.',
        );
        return;
      }
      final res = await releaseService.transport.fetch(
        manifestUri,
        headers: const {'accept': 'application/json'},
        maxBytes: 256 * 1024,
      );
      final manifest = UpdateManifest.tryParse(res.text);
      if (manifest == null) {
        addAttempt(
          'mirror',
          label,
          UpdateCheckStatus.invalidManifest,
          'Манифест зеркала повреждён или имеет неподдерживаемый формат.',
        );
        return;
      }
      final spec = manifest.files[platformKey];
      if (spec == null) {
        addAttempt(
          'mirror',
          label,
          UpdateCheckStatus.unsupportedPlatform,
          'В обновлении ${manifest.version} нет файла для платформы «$platformKey».',
          version: manifest.version,
          build: manifest.buildNumber,
        );
        return;
      }
      if (!isNewerAppVersion(
        candidateVersion: manifest.version,
        candidateBuild: manifest.buildNumber,
      )) {
        addAttempt(
          'mirror',
          label,
          UpdateCheckStatus.upToDate,
          'Установлена актуальная версия $appVersionName ($appVersionCode).',
          version: manifest.version,
          build: manifest.buildNumber,
        );
        return;
      }
      final lastSlash = manifestUri.path.lastIndexOf('/');
      final basePath = lastSlash >= 0
          ? manifestUri.path.substring(0, lastSlash + 1)
          : '/';
      final baseUri = manifestUri.replace(
        path: basePath,
        query: '',
        fragment: '',
      );
      final packageUri = baseUri.resolve(spec.fileName);
      if (!UpdateUrlPolicy.isValidUpdateUrl(packageUri)) {
        addAttempt(
          'mirror',
          label,
          UpdateCheckStatus.error,
          'Зеркало содержит недопустимую ссылку на файл обновления.',
          version: manifest.version,
          build: manifest.buildNumber,
        );
        return;
      }
      addAttempt(
        'mirror',
        label,
        UpdateCheckStatus.updateAvailable,
        'Доступно обновление ${manifest.version} (сборка ${manifest.buildNumber}).',
        version: manifest.version,
        build: manifest.buildNumber,
      );
      pending.add(
        _PendingUpdate(
          source: 'mirror',
          label: label,
          manifest: manifest,
          spec: spec,
          platformKey: platformKey,
          priority: 1,
          download: (target, onProgress) {
            final maxBytes =
                spec.sizeBytes > 0 && spec.sizeBytes <= maxUpdatePackageBytes
                ? spec.sizeBytes
                : maxUpdatePackageBytes;
            return releaseService.transport.download(
              packageUri,
              target,
              headers: const {'accept': 'application/octet-stream'},
              maxBytes: maxBytes,
              expectedTotal:
                  spec.sizeBytes > 0 && spec.sizeBytes <= maxUpdatePackageBytes
                  ? spec.sizeBytes
                  : null,
              onProgress: onProgress,
              timeout: const Duration(seconds: 30),
            );
          },
        ),
      );
    } catch (e) {
      addAttempt(
        'mirror',
        label,
        UpdateCheckStatus.error,
        'Зеркало: ${HttpUpdateTransport.friendlyError(e)}',
      );
    }
  }

  /// Downloads one asset from a GitHub release into [targetDir].
  ///
  /// * `docradar_update.json` is parsed/validated and returned as [manifest];
  /// * packages are verified against [expectedSha256]/[expectedSize] when the
  ///   cached release manifest provides them; otherwise GitHub's declared size
  ///   and safe URL are enforced.
  Future<ReleaseAssetDownloadResult> downloadReleaseAsset({
    required ReleaseInfo release,
    required ReleaseAsset asset,
    required Directory targetDir,
    String? expectedSha256,
    int? expectedSize,
    void Function(int received, int? total)? onProgress,
  }) async {
    try {
      if (!UpdateFileSpec.isSafeFileName(asset.name)) {
        return const ReleaseAssetDownloadResult(
          ok: false,
          message: 'Недопустимое имя файла релиза.',
        );
      }
      final uri = Uri.tryParse(asset.downloadUrl);
      if (uri == null ||
          !UpdateUrlPolicy.isValidGitHubAssetUrl(
            uri,
            releaseService.repo,
            asset.name,
          )) {
        return const ReleaseAssetDownloadResult(
          ok: false,
          message: 'Недопустимая ссылка на файл релиза.',
        );
      }
      targetDir.createSync(recursive: true);
      final target = File(p.join(targetDir.path, asset.name));
      if (asset.isManifest) {
        final fetched = await releaseService.transport.fetch(
          uri,
          headers: const {'accept': 'application/vnd.github+json'},
          maxBytes: 256 * 1024,
        );
        final manifest = UpdateManifest.tryParse(fetched.text);
        if (manifest == null) {
          return const ReleaseAssetDownloadResult(
            ok: false,
            message:
                'Манифест релиза повреждён или имеет неподдерживаемый формат.',
          );
        }
        await target.writeAsString(fetched.text, flush: true);
        return ReleaseAssetDownloadResult(
          ok: true,
          message:
              'Манифест обновления ${manifest.version} (сборка ${manifest.buildNumber}) проверен.',
          file: target,
          manifest: manifest,
        );
      }
      final expectedHash = expectedSha256?.trim().toLowerCase();
      final received = await releaseService.downloadAsset(
        asset: asset,
        target: target,
        expectedSha256Size: expectedSize,
        expectedSha256: expectedHash,
        onProgress: onProgress,
      );
      if (expectedHash == null) {
        // No manifest hash for this asset: at least enforce a stable size.
        if (expectedSize != null &&
            expectedSize > 0 &&
            received != expectedSize) {
          try {
            target.deleteSync();
          } catch (_) {}
          return const ReleaseAssetDownloadResult(
            ok: false,
            message: 'Размер скачанного файла не совпадает с ожидаемым.',
          );
        }
      }
      return ReleaseAssetDownloadResult(
        ok: true,
        message: expectedHash != null
            ? 'Файл ${asset.name} скачан, размер и SHA-256 проверены.'
            : 'Файл ${asset.name} скачан (размер проверен).',
        file: target,
      );
    } catch (e) {
      return ReleaseAssetDownloadResult(
        ok: false,
        message: HttpUpdateTransport.friendlyError(e),
      );
    }
  }

  static UpdateSourceAttempt _preferSource(List<UpdateSourceAttempt> items) {
    int rank(String source) => switch (source) {
      'github' => 0,
      'mirror' => 1,
      _ => 2,
    };
    return items.reduce((a, b) => rank(a.source) <= rank(b.source) ? a : b);
  }

  static String _primarySource({
    required bool includeGitHub,
    required bool mirrorConfigured,
  }) {
    if (includeGitHub) return 'github';
    if (mirrorConfigured) return 'mirror';
    return 'local';
  }

  static String _combineFailures(List<UpdateSourceAttempt> failures) {
    final parts = <String>[];
    for (final f in failures) {
      final msg = f.message.trim();
      final withLabel = msg.startsWith('${f.label}:') || msg.contains(f.label)
          ? msg
          : '${f.label}: $msg';
      if (!parts.contains(withLabel)) parts.add(withLabel);
    }
    return parts.join(' · ');
  }

  static void _replaceAttempt(
    List<UpdateSourceAttempt> attempts,
    UpdateSourceAttempt next,
  ) {
    final idx = attempts.indexWhere((a) => a.source == next.source);
    if (idx >= 0) {
      attempts[idx] = next;
    } else {
      attempts.add(next);
    }
  }

  static int _comparePending(_PendingUpdate a, _PendingUpdate b) {
    final cmp = _compareVersionNames(a.manifest.version, b.manifest.version);
    if (cmp != 0) return -cmp;
    if (a.manifest.buildNumber != b.manifest.buildNumber) {
      return b.manifest.buildNumber.compareTo(a.manifest.buildNumber);
    }
    return a.priority.compareTo(b.priority);
  }

  /// Re-verifies the candidate file and installs it.
  ///
  /// * Android: copies the verified APK into the app cache subfolder
  ///   `docradar_updates/` exposed through FileProvider and asks the native
  ///   installer to open the system package installer.
  /// * Windows: validates the update ZIP, stages it, spawns a detached
  ///   PowerShell updater that waits for this process to exit, extracts the
  ///   ZIP over the app folder, restarts the exe and cleans up; then
  ///   [beforeExit] is awaited (lock the vault) and the process exits.
  Future<UpdateInstallResult> installUpdate(
    UpdateCandidate candidate, {
    required Directory appDir,
    required Future<void> Function() beforeExit,
  }) async {
    try {
      if (!candidate.file.existsSync()) {
        return const UpdateInstallResult(
          ok: false,
          message: 'Файл обновления больше не существует. Повторите проверку.',
        );
      }
      final hash = await _hashFile(candidate.file);
      if (hash != candidate.spec.sha256) {
        return const UpdateInstallResult(
          ok: false,
          message:
              'Файл обновления изменился после проверки. Установка отменена.',
        );
      }
      if (candidate.platformKey == 'android') {
        return await _installAndroid(candidate);
      }
      if (candidate.platformKey == 'windows') {
        return await _installWindows(
          candidate,
          appDir: appDir,
          beforeExit: beforeExit,
        );
      }
      return UpdateInstallResult(
        ok: false,
        message:
            'Автоматическая установка не поддерживается на платформе «${candidate.platformKey}».',
      );
    } catch (e) {
      return UpdateInstallResult(
        ok: false,
        message: 'Не удалось установить обновление: $e',
      );
    }
  }

  Future<UpdateInstallResult> _installAndroid(UpdateCandidate candidate) async {
    Directory cacheRoot;
    if (AppPathsResolver.isPortable) {
      cacheRoot = AppPathsResolver.tempRoot;
    } else {
      try {
        cacheRoot = await getTemporaryDirectory();
      } catch (_) {
        cacheRoot = Directory.systemTemp;
      }
    }
    final dir = Directory(p.join(cacheRoot.path, 'docradar_updates'));
    final target = File(p.join(dir.path, candidate.spec.fileName));
    final sameFile = p.equals(
      candidate.file.absolute.path,
      target.absolute.path,
    );
    if (!sameFile) {
      if (dir.existsSync()) {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      }
      dir.createSync(recursive: true);
      await candidate.file.copy(target.path);
    }
    final installer = _androidInstaller ?? _defaultAndroidInstaller;
    final status = await installer(target.path);
    final normalized = status.trim();
    if (normalized == 'started') {
      return const UpdateInstallResult(
        ok: true,
        message: 'Открыто системное окно установки APK. Подтвердите установку обновления.',
      );
    }
    if (normalized == 'permission_required') {
      return const UpdateInstallResult(
        ok: false,
        permissionRequired: true,
        message: 'Разрешите установку приложений из неизвестных источников для DocRadar в открывшихся настройках и повторите установку.',
      );
    }
    if (normalized.startsWith('error:')) {
      return UpdateInstallResult(
        ok: false,
        message:
            'Установщик Android сообщил об ошибке: ${normalized.substring(6).trim()}',
      );
    }
    return UpdateInstallResult(
      ok: false,
      message: 'Установщик Android вернул неожиданный ответ: $normalized',
    );
  }

  static Future<String> _defaultAndroidInstaller(String apkPath) async {
    try {
      final res = await _updaterChannel.invokeMethod<String>(
        'installApk',
        apkPath,
      );
      return res ?? 'error: нет ответа от нативной части';
    } catch (e) {
      return 'error: $e';
    }
  }

  /// Validates a Windows update ZIP before extraction: every entry must be a
  /// relative path without `..`, absolute roots or drive letters.
  static bool isSafeUpdateZip(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      if (archive.files.isEmpty) return false;
      var files = 0;
      const reserved = {
        'CON',
        'PRN',
        'AUX',
        'NUL',
        'COM1',
        'COM2',
        'COM3',
        'COM4',
        'COM5',
        'COM6',
        'COM7',
        'COM8',
        'COM9',
        'LPT1',
        'LPT2',
        'LPT3',
        'LPT4',
        'LPT5',
        'LPT6',
        'LPT7',
        'LPT8',
        'LPT9',
      };
      for (final f in archive.files) {
        final name = f.name.replaceAll('\\', '/');
        if (name.isEmpty ||
            name.startsWith('/') ||
            RegExp(r'^[A-Za-z]:').hasMatch(name) ||
            name.contains(':') ||
            name.contains('\u0000')) {
          return false;
        }
        if (RegExp(r'[\x00-\x1f]').hasMatch(name)) return false;
        final segments = name.split('/');
        if (segments.any((s) => s.isEmpty)) return false;
        for (final s in segments) {
          if (s == '..' || s == '.') return false;
          if (s.endsWith('.') || s.endsWith(' ')) return false;
          final base = s.split('.').first.toUpperCase();
          if (reserved.contains(base)) return false;
        }
        if (f.isFile) files++;
      }
      return files > 0;
    } catch (_) {
      return false;
    }
  }

  static List<int> _utf16Le(String source) {
    final out = <int>[];
    for (final unit in source.codeUnits) {
      out.add(unit & 0xff);
      out.add((unit >> 8) & 0xff);
    }
    return out;
  }

  /// Safely removes leftover downloaded APKs in `<temp>/docradar_updates`
  /// after an Android in-place update completes. Never throws.
  static Future<void> cleanupStaleAndroidCache() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final cacheRoot = await getTemporaryDirectory();
      final dir = Directory(p.join(cacheRoot.path, 'docradar_updates'));
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  }

  static const String _windowsUpdaterScript = r'''
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$pidToWait = [int]$env:DOCRADAR_UPDATE_PID
$zip = $env:DOCRADAR_UPDATE_ZIP
$target = $env:DOCRADAR_UPDATE_TARGET
$exe = $env:DOCRADAR_UPDATE_EXE
$log = $env:DOCRADAR_UPDATE_LOG
$isPortable = $env:DOCRADAR_UPDATE_PORTABLE -eq '1'
$noLaunch = $env:DOCRADAR_UPDATE_NO_LAUNCH -eq '1'
$stage = Join-Path (Split-Path -Parent $zip) 'extract'
try {
  try { Wait-Process -Id $pidToWait -Timeout 120 -ErrorAction SilentlyContinue } catch {}
  Start-Sleep -Milliseconds 600
  if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
  New-Item -ItemType Directory -Path $stage -Force | Out-Null
  try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $stage)
  } catch {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Path $stage -Force | Out-Null
    Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
  }
  $sourceRoot = $stage
  $exeLeaf = Split-Path -Leaf $exe
  if (-not (Test-Path -LiteralPath (Join-Path $stage $exeLeaf))) {
    $nestedExe = Get-ChildItem -LiteralPath $stage -Directory | ForEach-Object {
      $cand = Join-Path $_.FullName $exeLeaf
      if (Test-Path -LiteralPath $cand) { $cand }
    } | Select-Object -First 1
    if ($nestedExe) { $sourceRoot = Split-Path -Parent $nestedExe }
  }
  $portableMarker = Join-Path $target 'portable.mode'
  $hadPortable = Test-Path -LiteralPath $portableMarker
  foreach ($f in (Get-ChildItem -LiteralPath $sourceRoot -Recurse -File)) {
    $rel = $f.FullName.Substring($sourceRoot.Length).TrimStart('\', '/')
    $norm = $rel.Replace('/', '\')
    if ($norm -ieq 'portable.mode') { continue }
    if ($norm -imatch '^data\\(vault|logs|backups|updates|bin|tmp)(\\|$)') { continue }
    if ($norm -imatch '^data\\(config\.json|settings\.json|secrets\.enc|\.secrets\.key|device\.json|releases_cache\.json|calendar_update\.json|tray_icon\.ico)$') { continue }
    $dest = Join-Path $target $rel
    $destDir = Split-Path -Parent $dest
    if (-not (Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }
    $copied = $false
    for ($i = 0; $i -lt 8; $i++) {
      try { Copy-Item -LiteralPath $f.FullName -Destination $dest -Force; $copied = $true; break } catch { Start-Sleep -Milliseconds 500 }
    }
    if (-not $copied) { throw "Failed to copy $rel" }
  }
  if ($hadPortable -and -not (Test-Path -LiteralPath $portableMarker)) { New-Item -ItemType File -Path $portableMarker -Force | Out-Null }
  if (-not $noLaunch) {
    if ($isPortable) { Start-Process -FilePath $exe -ArgumentList '--portable' } else { Start-Process -FilePath $exe }
  }
  Start-Sleep -Milliseconds 400
  if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
  if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
  if (Test-Path -LiteralPath $log) { Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue }
  if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath)) { Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue }
  exit 0
} catch {
  try { $_ | Out-File -FilePath $log -Encoding UTF8 } catch {}
  try { if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue } } catch {}
  exit 1
}
''';

  static String get windowsUpdaterEncodedCommand =>
      base64.encode(_utf16Le(_windowsUpdaterScript));

  Future<UpdateInstallResult> _installWindows(
    UpdateCandidate candidate, {
    required Directory appDir,
    required Future<void> Function() beforeExit,
  }) async {
    final custom = _windowsUpdater;
    if (custom != null) {
      final ok = await custom(candidate, appDir, pid);
      if (!ok) {
        return const UpdateInstallResult(
          ok: false,
          message: 'Не удалось запустить установщик обновления Windows.',
        );
      }
      await beforeExit();
      _exitApp(0);
      return const UpdateInstallResult(
        ok: true,
        restarting: true,
        message: 'Обновление установлено, приложение перезапускается.',
      );
    }
    final bytes = await candidate.file.readAsBytes();
    if (!isSafeUpdateZip(bytes)) {
      return const UpdateInstallResult(
        ok: false,
        message: 'Архив обновления повреждён или содержит недопустимые пути.',
      );
    }
    final exePath = Platform.resolvedExecutable;
    final exeDir = File(exePath).parent;
    // Make sure we can write next to the executable before exiting the app.
    try {
      final probe = File(
        p.join(
          exeDir.path,
          '.docradar_update_probe_${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      probe.writeAsStringSync('ok', flush: true);
      probe.deleteSync();
    } catch (_) {
      return const UpdateInstallResult(
        ok: false,
        message: 'Папка установки защищена от записи. Распакуйте архив обновления вручную в папку программы или запустите DocRadar с правами администратора.',
      );
    }
    final stagedDir = Directory(p.join(appDir.path, 'updates', 'staged'))
      ..createSync(recursive: true);
    final stagedZip = File(p.join(stagedDir.path, candidate.spec.fileName));
    await stagedZip.writeAsBytes(bytes, flush: true);
    final logFile = File(p.join(stagedDir.path, 'update_log.txt'));
    if (logFile.existsSync()) {
      try {
        logFile.deleteSync();
      } catch (_) {}
    }
    final scriptFile = File(p.join(stagedDir.path, 'apply_update.ps1'));
    await scriptFile.writeAsString(_windowsUpdaterScript, flush: true);
    final args = [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      scriptFile.path,
    ];
    final env = <String, String>{
      'DOCRADAR_UPDATE_ZIP': stagedZip.path,
      'DOCRADAR_UPDATE_TARGET': exeDir.path,
      'DOCRADAR_UPDATE_EXE': exePath,
      'DOCRADAR_UPDATE_PID': '$pid',
      'DOCRADAR_UPDATE_LOG': logFile.path,
      'DOCRADAR_UPDATE_PORTABLE': AppPathsResolver.isPortable ? '1' : '0',
    };
    try {
      await Process.start(
        'powershell.exe',
        args,
        environment: env,
        mode: ProcessStartMode.detached,
      );
    } catch (e) {
      return UpdateInstallResult(
        ok: false,
        message: 'Не удалось запустить установщик обновления Windows: $e',
      );
    }
    await beforeExit();
    _exitApp(0);
    return const UpdateInstallResult(
      ok: true,
      restarting: true,
      message: 'Обновление установлено, приложение перезапускается.',
    );
  }
}

class _PendingUpdate {
  _PendingUpdate({
    required this.source,
    required this.label,
    required this.manifest,
    required this.spec,
    required this.platformKey,
    required this.priority,
    this.localFile,
    this.download,
    this.hasManifest = true,
  });

  final String source;
  final String label;
  final UpdateManifest manifest;
  final UpdateFileSpec spec;
  final String platformKey;
  final int priority;
  final File? localFile;
  final bool hasManifest;
  final Future<int> Function(
    File target,
    void Function(int received, int? total)? onProgress,
  )?
  download;
}

class _UpdateSourceFailure implements Exception {
  _UpdateSourceFailure(this.status, this.message);
  final UpdateCheckStatus status;
  final String message;
}

int _compareVersionNames(String a, String b) {
  List<int> parts(String s) {
    final core = s.trim().split('+').first.split('-').first;
    return core.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  }

  final pa = parts(a);
  final pb = parts(b);
  final len = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < len; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  return 0;
}
