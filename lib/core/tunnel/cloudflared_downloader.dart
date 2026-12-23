import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import 'tunnel_manager.dart' show TunnelException;

export 'tunnel_manager.dart' show TunnelException;

/// Locates or downloads the official `cloudflared` binary and verifies its
/// SHA-256 digest before making it available to [TunnelManager].
class CloudflaredDownloader {
  CloudflaredDownloader({
    Dio? dio,
    this.releasesUrl =
        'https://api.github.com/repos/cloudflare/cloudflared/releases/latest',
    String? binaryName,
    String? assetName,
    this.pathLookup,
    bool? isWindows,
    bool? isMacOS,
  }) : _dio = dio ?? Dio(),
       _binaryNameOverride = binaryName,
       _assetNameOverride = assetName,
       _isWindows = isWindows ?? Platform.isWindows,
       _isMacOS =
           isMacOS ?? (!(isWindows ?? Platform.isWindows) && Platform.isMacOS);

  final String releasesUrl;
  final Dio _dio;
  final String? _binaryNameOverride;
  final String? _assetNameOverride;
  final Future<String?> Function(String binaryName)? pathLookup;
  final bool _isWindows;
  final bool _isMacOS;

  String get _binaryName =>
      _binaryNameOverride ?? (_isWindows ? 'cloudflared.exe' : 'cloudflared');

  String get _assetName {
    final override = _assetNameOverride?.trim();
    if (override != null && override.isNotEmpty) return override;
    if (_isWindows) return 'cloudflared-windows-amd64.exe';
    if (_isMacOS) return 'cloudflared-darwin-amd64.tgz';
    return 'cloudflared-linux-amd64';
  }

  /// Looks for `cloudflared.exe` / `cloudflared` in `<appDir>/bin`, `<appDir>`
  /// and then in `PATH`.
  Future<String?> findBinary({Directory? appDir}) async {
    final name = _binaryName;
    if (appDir != null) {
      final candidates = <File>[
        File(p.join(appDir.path, 'bin', name)),
        File(p.join(appDir.path, name)),
      ];
      for (final candidate in candidates) {
        if (await candidate.exists()) {
          return candidate.path;
        }
      }
    }
    final lookup = pathLookup ?? _lookupInPath;
    try {
      final found = await lookup(name);
      if (found == null) return null;
      for (final line in const LineSplitter().convert(found)) {
        final trimmed = line.trim();
        if (trimmed.isNotEmpty) return trimmed;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Returns an existing binary or downloads and verifies it into
  /// `<appDir>/bin/<binaryName>`.
  Future<File> ensureBinary({
    required Directory appDir,
    void Function(String stage, double progress)? onProgress,
  }) async {
    onProgress?.call('checking', 0.0);
    final existing = await findBinary(appDir: appDir);
    if (existing != null) {
      onProgress?.call('ready', 1.0);
      return File(existing);
    }

    onProgress?.call('release', 0.05);
    final release = await _fetchLatestRelease();
    final rawAssets = release['assets'];
    if (rawAssets is! List) {
      throw StateError('invalid_release_assets');
    }
    final selected = _chooseAsset(rawAssets);
    final expected = await _resolveExpectedDigest(selected, rawAssets);
    if (expected == null) {
      throw StateError('missing_sha256_digest');
    }
    final rawUrl = selected['browser_download_url'];
    if (rawUrl is! String || rawUrl.isEmpty) {
      throw StateError('missing_asset_download_url');
    }
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) {
      throw StateError('invalid_asset_download_url');
    }

    final target = File(p.join(appDir.path, 'bin', _binaryName));
    final selectedName = (selected['name'] as String?)?.toLowerCase() ?? '';
    final isArchive =
        _isMacOS ||
        selectedName.endsWith('.tgz') ||
        selectedName.endsWith('.tar.gz');
    final downloadTarget = isArchive
        ? File('${target.path}.archive.tgz')
        : target;
    onProgress?.call('downloading', 0.1);
    final file = await downloadVerified(
      url: uri,
      expectedSha256: expected,
      target: downloadTarget,
      downloader: (downloadUri, part) async {
        await _downloadToFile(downloadUri, part, (received, total) {
          final fraction = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
          onProgress?.call('downloading', 0.1 + 0.8 * fraction);
        });
        onProgress?.call('verifying', 0.9);
      },
    );
    File binary = file;
    if (isArchive) {
      // Official macOS releases ship `cloudflared` inside a .tgz archive.
      try {
        await target.parent.create(recursive: true);
        final archive = TarDecoder().decodeBytes(
          GZipDecoder().decodeBytes(await file.readAsBytes()),
        );
        ArchiveFile? entry;
        for (final candidate in archive) {
          if (!candidate.isFile) continue;
          if (p.basename(candidate.name) == _binaryName) {
            entry = candidate;
            break;
          }
          entry ??= candidate;
        }
        if (entry == null) throw TunnelException('archive_empty');
        final tmp = File('${target.path}.extract');
        try {
          await tmp.writeAsBytes(entry.content as List<int>, flush: true);
          if (await target.exists()) await target.delete();
          await tmp.rename(target.path);
        } finally {
          try {
            if (await tmp.exists()) await tmp.delete();
          } catch (_) {}
        }
        binary = target;
      } on TunnelException {
        rethrow;
      } catch (_) {
        throw TunnelException('archive_extract_failed');
      } finally {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }
    if (!_isWindows) {
      // Downloaded unix binaries are not executable by default.
      try {
        await Process.run('chmod', ['+x', binary.path]);
      } catch (_) {}
    }
    onProgress?.call('done', 1.0);
    return binary;
  }

  /// Streams [File] through SHA-256 and returns lowercase hex.
  static Future<String> sha256File(File file) async {
    final digest = await crypto.sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// Downloads into `<target>.part`, verifies the SHA-256 digest and only then
  /// atomically renames it over [target]. A `.part` file is never left behind.
  static Future<File> downloadVerified({
    required Uri url,
    required String expectedSha256,
    required File target,
    required Future<void> Function(Uri uri, File part) downloader,
    void Function(int received, int total)? onProgress,
  }) async {
    final expected = _normalizeExpectedSha256(expectedSha256);
    final part = File('${target.path}.part');
    try {
      await target.parent.create(recursive: true);
      if (await part.exists()) await part.delete();
      await downloader(url, part);
      if (!await part.exists()) {
        throw TunnelException('download_missing');
      }
      final length = await part.length();
      onProgress?.call(length, length);
      final actual = await sha256File(part);
      if (!_constantTimeEquals(actual.toLowerCase(), expected)) {
        throw TunnelException('checksum_mismatch');
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      return target;
    } finally {
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {
        // Best-effort cleanup; never leave a .part file behind.
      }
    }
  }

  Future<Map<String, dynamic>> _fetchLatestRelease() async {
    try {
      final response = await _dio.get<dynamic>(
        releasesUrl,
        options: Options(
          responseType: ResponseType.json,
          headers: <String, dynamic>{
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'DocRadar',
          },
        ),
      );
      dynamic data = response.data;
      if (data is String) {
        data = jsonDecode(data);
      }
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      throw StateError('invalid_release_response');
    } on DioException catch (error) {
      throw TunnelException('release_fetch_failed: ${error.type.name}');
    }
  }

  Map<String, dynamic> _chooseAsset(List<dynamic> assets) {
    final maps = <Map<String, dynamic>>[];
    for (final asset in assets) {
      if (asset is Map) {
        maps.add(Map<String, dynamic>.from(asset));
      }
    }
    final desired = _assetName;
    for (final asset in maps) {
      if (asset['name'] == desired) return asset;
    }
    for (final asset in maps) {
      final name = (asset['name'] as String?)?.toLowerCase() ?? '';
      if (!name.contains('cloudflared')) continue;
      if (_isWindows) {
        if (name.contains('windows-amd64') && name.endsWith('.exe')) {
          return asset;
        }
      } else if (_isMacOS) {
        if (name.contains('darwin-amd64') &&
            (name.endsWith('.tgz') || name.endsWith('.tar.gz'))) {
          return asset;
        }
      } else if (name.contains('linux-amd64')) {
        return asset;
      }
    }
    throw StateError('cloudflared_asset_not_found');
  }

  Future<String?> _resolveExpectedDigest(
    Map<String, dynamic> asset,
    List<dynamic> assets,
  ) async {
    final direct = _extractDigest(asset);
    if (direct != null) return direct;
    if (asset['digest'] != null || asset['sha256'] != null) {
      throw StateError('invalid_sha256_digest');
    }

    final assetName = (asset['name'] as String?)?.toLowerCase() ?? '';
    Map<String, dynamic>? checksumAsset;
    for (final raw in assets) {
      if (raw is! Map) continue;
      final candidate = Map<String, dynamic>.from(raw);
      final name = (candidate['name'] as String?)?.toLowerCase() ?? '';
      if (name.isEmpty) continue;
      if (name == '$assetName.sha256' ||
          name == '$assetName.sha256.txt' ||
          name == 'checksums.txt' ||
          name == 'checksums.sha256') {
        checksumAsset = candidate;
        break;
      }
    }
    if (checksumAsset == null) return null;

    final rawUrl = checksumAsset['browser_download_url'];
    if (rawUrl is! String || rawUrl.isEmpty) {
      throw StateError('invalid_checksum_asset');
    }
    try {
      final response = await _dio.get<dynamic>(
        rawUrl,
        options: Options(
          responseType: ResponseType.plain,
          headers: <String, dynamic>{'User-Agent': 'DocRadar'},
        ),
      );
      final text = response.data?.toString() ?? '';
      String? firstMatch;
      for (final line in const LineSplitter().convert(text)) {
        final match = RegExp(r'\b([0-9a-fA-F]{64})\b').firstMatch(line);
        if (match == null) continue;
        final hash = match.group(1)!.toLowerCase();
        if (assetName.isNotEmpty && line.toLowerCase().contains(assetName)) {
          return hash;
        }
        firstMatch ??= hash;
      }
      if (firstMatch != null) return firstMatch;
      throw StateError('invalid_sha256_checksum_asset');
    } on DioException catch (error) {
      throw TunnelException('checksum_fetch_failed: ${error.type.name}');
    }
  }

  String? _extractDigest(Map<String, dynamic> asset) {
    final digest = asset['digest'];
    if (digest is String) {
      final parsed = _parseSha256(digest);
      if (parsed != null) return parsed;
    }
    final sha = asset['sha256'];
    if (sha is String) {
      final parsed = _parseSha256(sha);
      if (parsed != null) return parsed;
    }
    return null;
  }

  static String? _parseSha256(String raw) {
    var value = raw.trim();
    if (value.toLowerCase().startsWith('sha256:')) {
      value = value.substring('sha256:'.length).trim();
    }
    value = value.toLowerCase();
    if (RegExp(r'^[0-9a-f]{64}$').hasMatch(value)) return value;
    return null;
  }

  static String _normalizeExpectedSha256(String raw) {
    var value = raw.trim();
    if (value.toLowerCase().startsWith('sha256:')) {
      value = value.substring('sha256:'.length).trim();
    }
    value = value.toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(value)) {
      throw ArgumentError.value(raw, 'expectedSha256', 'Expected SHA-256 hex');
    }
    return value;
  }

  static bool _constantTimeEquals(String a, String b) {
    final aUnits = a.codeUnits;
    final bUnits = b.codeUnits;
    if (aUnits.length != bUnits.length) return false;
    var diff = 0;
    for (var i = 0; i < aUnits.length; i++) {
      diff |= aUnits[i] ^ bUnits[i];
    }
    return diff == 0;
  }

  Future<void> _downloadToFile(
    Uri uri,
    File part,
    void Function(int received, int total)? onProgress,
  ) async {
    final ResponseBody body;
    try {
      final response = await _dio.get<ResponseBody>(
        uri.toString(),
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: true,
          headers: <String, dynamic>{
            'Accept': 'application/octet-stream',
            'User-Agent': 'DocRadar',
          },
        ),
      );
      final data = response.data;
      if (data == null) {
        throw TunnelException('empty_download_response');
      }
      body = data;
    } on DioException catch (error) {
      throw TunnelException('download_failed: ${error.type.name}');
    }

    final total = body.contentLength >= 0 ? body.contentLength : -1;
    final sink = part.openWrite();
    var received = 0;
    var sinkClosed = false;
    try {
      await for (final chunk in body.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      sinkClosed = true;
    } catch (_) {
      if (!sinkClosed) {
        try {
          await sink.close();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<String?> _lookupInPath(String name) async {
    final pathVar =
        Platform.environment['PATH'] ?? Platform.environment['Path'] ?? '';
    if (pathVar.isEmpty) return null;
    final separator = _isWindows ? ';' : ':';
    for (final rawDir in pathVar.split(separator)) {
      var dir = rawDir.trim();
      if (dir.length >= 2 && dir.startsWith('"') && dir.endsWith('"')) {
        dir = dir.substring(1, dir.length - 1);
      }
      if (dir.isEmpty) continue;
      try {
        final candidate = File(p.join(dir, name));
        if (await candidate.exists()) return candidate.path;
      } catch (_) {
        // Skip unreadable PATH entries.
      }
    }
    return null;
  }
}
