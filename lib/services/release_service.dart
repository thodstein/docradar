import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;

import 'update_models.dart';

/// Default GitHub repository that publishes DocRadar releases.
const String defaultGitHubReleasesRepo = 'thodstein/docradar';

/// Hard cap for downloaded update packages (the current APK is ~170 MB).
const int maxUpdatePackageBytes = maxUpdateFileBytes;

/// URL policy for update metadata/packages:
/// * `https` is accepted for remote sources;
/// * plain `http` is accepted only for loopback mirrors (local tests/PC);
/// * embedded credentials (`user:pass@`), fragments and non-http schemes are
///   rejected so secrets never end up in logs or manifests.
class UpdateUrlPolicy {
  UpdateUrlPolicy._();

  static bool isLoopbackHost(String host) {
    final h = host.toLowerCase();
    return h == 'localhost' || h == '127.0.0.1' || h == '::1' || h == '[::1]';
  }

  static bool isValidUpdateUrl(Uri uri) {
    if (uri.scheme != 'https' && uri.scheme != 'http') return false;
    if (uri.host.isEmpty) return false;
    if (uri.userInfo.isNotEmpty) return false;
    if (uri.hasFragment) return false;
    if (uri.scheme == 'http' && !isLoopbackHost(uri.host)) return false;
    return true;
  }

  static bool isValidGitHubReleaseUrl(Uri uri, String repo) {
    if (uri.scheme != 'https' || uri.host.toLowerCase() != 'github.com') {
      return false;
    }
    if (uri.userInfo.isNotEmpty) return false;
    final prefix = '/$repo/releases';
    final path = uri.path;
    return path == prefix || path.startsWith('$prefix/');
  }

  static bool isValidGitHubAssetUrl(Uri uri, String repo, String assetName) {
    if (!isValidGitHubReleaseUrl(uri, repo)) return false;
    if (uri.hasQuery || uri.hasFragment) return false;
    final repoSegments = repo.split('/').where((s) => s.isNotEmpty).toList();
    final segments = uri.pathSegments;
    // /<owner>/<repo>/releases/download/<tag>/<assetName>
    if (segments.length != repoSegments.length + 4) return false;
    for (var i = 0; i < repoSegments.length; i++) {
      if (segments[i] != repoSegments[i]) return false;
    }
    if (segments[repoSegments.length] != 'releases') return false;
    if (segments[repoSegments.length + 1] != 'download') return false;
    final tag = segments[repoSegments.length + 2];
    if (tag.isEmpty || tag == '.' || tag == '..') return false;
    final name = segments.last;
    if (name == '.' || name == '..' || name != assetName) return false;
    return !segments.any((s) => s == '.' || s == '..');
  }
}

class UpdateHttpException implements Exception {
  UpdateHttpException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class FetchedResource {
  const FetchedResource({
    required this.bytes,
    required this.uri,
    this.contentType,
    this.contentLength,
  });

  final Uint8List bytes;
  final Uri uri;
  final String? contentType;
  final int? contentLength;

  String get text => utf8.decode(bytes, allowMalformed: true);
}

/// Minimal HTTP abstraction for update/release downloads, injectable in tests.
abstract class UpdateTransport {
  Future<FetchedResource> fetch(
    Uri uri, {
    Map<String, String> headers = const {},
    int maxBytes = 512 * 1024,
    Duration timeout = const Duration(seconds: 15),
  });

  Future<int> download(
    Uri uri,
    File target, {
    Map<String, String> headers = const {},
    required int maxBytes,
    int? expectedTotal,
    void Function(int received, int? total)? onProgress,
    Duration timeout = const Duration(seconds: 30),
  });
}

/// Default [UpdateTransport] built on `dart:io` [HttpClient].
class HttpUpdateTransport implements UpdateTransport {
  HttpUpdateTransport({this.userAgent = 'DocRadar'});

  final String userAgent;

  static String friendlyError(Object error) {
    if (error is UpdateHttpException) return error.message;
    if (error is TimeoutException) {
      return 'Превышено время ожидания ответа сервера обновлений.';
    }
    if (error is HandshakeException) {
      return 'Ошибка TLS-сертификата сервера обновлений.';
    }
    if (error is SocketException) {
      return 'Нет соединения с сервером обновлений (проверьте интернет или укажите зеркало).';
    }
    if (error is HttpException) {
      return 'Сетевая ошибка при обращении к серверу обновлений.';
    }
    return 'Ошибка сети: ${error.runtimeType}';
  }

  HttpClient _client() {
    return HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = userAgent
      ..maxConnectionsPerHost = 4;
  }

  Future<({HttpClientResponse response, Uri uri})> _open(
    HttpClient client,
    Uri uri,
    Map<String, String> headers,
    Duration timeout,
  ) async {
    var current = uri;
    for (var hop = 0; hop <= 5; hop++) {
      if (!UpdateUrlPolicy.isValidUpdateUrl(current)) {
        throw UpdateHttpException('Недопустимый адрес источника обновлений.');
      }
      final request = await client.getUrl(current).timeout(timeout);
      // Follow redirects manually so every hop is validated before the next
      // request is sent (no SSRF/downgrade through a malicious redirect).
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final response = await request.close().timeout(timeout);
      const redirectCodes = {301, 302, 303, 307, 308};
      if (redirectCodes.contains(response.statusCode)) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>().catchError((_) {});
        if (location == null || location.trim().isEmpty) {
          throw UpdateHttpException(
            'Сервер обновлений вернул пустой редирект.',
          );
        }
        final next = current.resolve(location.trim());
        if (current.scheme == 'https' && next.scheme != 'https') {
          throw UpdateHttpException(
            'Сервер обновлений попытался перенаправить на небезопасный адрес.',
          );
        }
        if (!UpdateUrlPolicy.isValidUpdateUrl(next)) {
          throw UpdateHttpException(
            'Недопустимый редирект сервера обновлений.',
          );
        }
        current = next;
        continue;
      }
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>().catchError((_) {});
        final code = response.statusCode;
        final message = switch (code) {
          403 || 429 =>
            'Сервер обновлений ограничил запросы (HTTP $code). Попробуйте позже или укажите зеркало.',
          404 => 'Манифест или файл обновления не найден (HTTP 404).',
          _ => 'Сервер обновлений вернул ошибку HTTP $code.',
        };
        throw UpdateHttpException(message, statusCode: code);
      }
      return (response: response, uri: current);
    }
    throw UpdateHttpException('Слишком много редиректов сервера обновлений.');
  }

  @override
  Future<FetchedResource> fetch(
    Uri uri, {
    Map<String, String> headers = const {},
    int maxBytes = 512 * 1024,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final client = _client();
    try {
      final opened = await _open(client, uri, headers, timeout);
      final response = opened.response;
      final declared = response.contentLength;
      if (declared > maxBytes) {
        await response.drain<void>().catchError((_) {});
        throw UpdateHttpException('Файл превышает допустимый размер.');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(timeout)) {
        if (builder.length + chunk.length > maxBytes) {
          throw UpdateHttpException('Файл превышает допустимый размер.');
        }
        builder.add(chunk);
      }
      return FetchedResource(
        bytes: builder.takeBytes(),
        uri: opened.uri,
        contentType: response.headers.contentType?.mimeType,
        contentLength: declared > 0 ? declared : null,
      );
    } finally {
      client.close(force: true);
    }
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
  }) async {
    final client = _client();
    IOSink? sink;
    var created = false;
    try {
      final opened = await _open(client, uri, headers, timeout);
      final response = opened.response;
      final total = response.contentLength > 0
          ? response.contentLength
          : expectedTotal;
      if (total != null && total > maxBytes) {
        await response.drain<void>().catchError((_) {});
        throw UpdateHttpException(
          'Файл обновления превышает допустимый размер.',
        );
      }
      if (response.contentLength > 0 &&
          maxBytes > 0 &&
          response.contentLength > maxBytes) {
        await response.drain<void>().catchError((_) {});
        throw UpdateHttpException(
          'Файл обновления превышает допустимый размер.',
        );
      }
      target.parent.createSync(recursive: true);
      if (target.existsSync()) target.deleteSync();
      sink = target.openWrite();
      created = true;
      var received = 0;
      await for (final chunk in response.timeout(timeout)) {
        received += chunk.length;
        if (received > maxBytes) {
          throw UpdateHttpException(
            'Файл обновления превышает допустимый размер.',
          );
        }
        sink.add(chunk);
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      return received;
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      if (created) {
        try {
          if (target.existsSync()) target.deleteSync();
        } catch (_) {}
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}

/// One asset (APK/ZIP/manifest/etc.) attached to a GitHub release.
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.sizeBytes,
    required this.downloadUrl,
    this.contentType,
    this.updatedAt,
  });

  final String name;
  final int sizeBytes;
  final String downloadUrl;
  final String? contentType;
  final DateTime? updatedAt;

  bool get isManifest => name == updateManifestFileName;
  bool get isWindowsPackage =>
      name == 'DocRadar-windows-x64-release.zip' ||
      name == 'DocRadar_Portable_Win64.zip';
  bool get isAndroidPackage =>
      name.startsWith('DocRadar-android-') && name.endsWith('.apk');
  bool get isUpdatePackage =>
      name == 'DocRadar-windows-x64-release.zip' ||
      name == 'DocRadar-android-release-universal.apk';

  Map<String, dynamic> toJson() => {
    'name': name,
    'size': sizeBytes,
    'download_url': downloadUrl,
    if (contentType != null) 'content_type': contentType,
    if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
  };

  static ReleaseAsset? tryParse(
    Object? raw, {
    String repo = defaultGitHubReleasesRepo,
  }) {
    if (raw is! Map) return null;
    final map = raw.cast<String, dynamic>();
    final name = (map['name'] ?? '').toString().trim();
    if (!UpdateFileSpec.isSafeFileName(name)) return null;
    final size = (map['size'] as num?)?.toInt() ?? -1;
    if (size < 0 || size > maxUpdatePackageBytes) return null;
    final rawUrl = (map['download_url'] ?? map['browser_download_url'] ?? '')
        .toString()
        .trim();
    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        !UpdateUrlPolicy.isValidGitHubAssetUrl(uri, repo, name)) {
      return null;
    }
    DateTime? updated;
    final rawUpdated = map['updated_at']?.toString();
    if (rawUpdated != null && rawUpdated.isNotEmpty) {
      updated = DateTime.tryParse(rawUpdated)?.toUtc();
    }
    return ReleaseAsset(
      name: name,
      sizeBytes: size,
      downloadUrl: uri.toString(),
      contentType: map['content_type']?.toString(),
      updatedAt: updated,
    );
  }
}

/// Public GitHub release metadata shown on the «Релизы GitHub» tab.
class ReleaseInfo {
  const ReleaseInfo({
    required this.id,
    required this.tagName,
    required this.name,
    required this.body,
    required this.prerelease,
    required this.htmlUrl,
    required this.assets,
    this.draft = false,
    this.publishedAt,
    this.createdAt,
    this.updatedAt,
  });

  final int id;
  final String tagName;
  final String name;
  final String body;
  final bool prerelease;
  final bool draft;
  final DateTime? publishedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String htmlUrl;
  final List<ReleaseAsset> assets;

  bool get isAutoLatest => tagName == 'auto-latest';

  String get displayName => name.trim().isNotEmpty ? name.trim() : tagName;

  /// Release date, preferring `published_at`, then `created_at`, then the
  /// newest asset update time (rolling `auto-latest` assets are replaced
  /// without changing the release publication date).
  DateTime? get effectiveDate {
    var best = publishedAt ?? createdAt ?? updatedAt;
    for (final asset in assets) {
      final t = asset.updatedAt;
      if (t != null && (best == null || t.isAfter(best))) best = t;
    }
    return best;
  }

  ReleaseAsset? get manifestAsset {
    for (final a in assets) {
      if (a.isManifest) return a;
    }
    return null;
  }

  ReleaseAsset? assetNamed(String name) {
    for (final a in assets) {
      if (a.name == name) return a;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'tag_name': tagName,
    'name': name,
    'body': body,
    'prerelease': prerelease,
    'draft': draft,
    if (publishedAt != null)
      'published_at': publishedAt!.toUtc().toIso8601String(),
    if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
    if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
    'html_url': htmlUrl,
    'assets': assets.map((a) => a.toJson()).toList(growable: false),
  };

  static ReleaseInfo? tryParse(
    Object? raw, {
    String repo = defaultGitHubReleasesRepo,
  }) {
    if (raw is! Map) return null;
    final map = raw.cast<String, dynamic>();
    final tag = (map['tag_name'] ?? '').toString().trim();
    if (tag.isEmpty || tag.length > 200) return null;
    if (RegExp(r'[\x00-\x1f]').hasMatch(tag)) return null;
    final htmlRaw = (map['html_url'] ?? '').toString().trim();
    final htmlUri = Uri.tryParse(htmlRaw);
    if (htmlUri == null ||
        !UpdateUrlPolicy.isValidGitHubReleaseUrl(htmlUri, repo)) {
      return null;
    }
    final rawAssets = map['assets'];
    final assets = <ReleaseAsset>[];
    if (rawAssets is List) {
      for (final item in rawAssets.take(100)) {
        try {
          final asset = ReleaseAsset.tryParse(item, repo: repo);
          if (asset != null) assets.add(asset);
        } catch (_) {
          // Skip malformed individual assets, keep the rest of the release.
        }
      }
    }
    DateTime? parseDate(Object? value) {
      final s = value?.toString();
      if (s == null || s.isEmpty) return null;
      return DateTime.tryParse(s)?.toUtc();
    }

    var name = (map['name'] ?? '').toString().trim();
    if (name.length > 300) name = name.substring(0, 300);
    var body = (map['body'] ?? '').toString();
    if (body.length > 30000) body = body.substring(0, 30000);
    return ReleaseInfo(
      id: (map['id'] as num?)?.toInt() ?? 0,
      tagName: tag,
      name: name,
      body: body,
      prerelease: map['prerelease'] == true,
      draft: map['draft'] == true,
      publishedAt: parseDate(map['published_at']),
      createdAt: parseDate(map['created_at']),
      updatedAt: parseDate(map['updated_at']),
      htmlUrl: htmlUri.toString(),
      assets: List<ReleaseAsset>.unmodifiable(assets),
    );
  }

  /// Returns a copy with [updatedAt] replaced (used by cache/tests).
  ReleaseInfo copyWith({DateTime? updatedAt}) => ReleaseInfo(
    id: id,
    tagName: tagName,
    name: name,
    body: body,
    prerelease: prerelease,
    draft: draft,
    publishedAt: publishedAt,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    htmlUrl: htmlUrl,
    assets: assets,
  );
}

/// Cached GitHub releases plus the newest resolved update manifest.
class ReleaseSnapshot {
  const ReleaseSnapshot({
    required this.releases,
    required this.fetchedAt,
    this.latestManifest,
    this.latestManifestRaw,
    this.latestManifestTag,
    this.manifestError,
  });

  final List<ReleaseInfo> releases;
  final DateTime fetchedAt;
  final UpdateManifest? latestManifest;
  final String? latestManifestRaw;
  final String? latestManifestTag;
  final String? manifestError;

  ReleaseInfo? get latestManifestRelease {
    final tag = latestManifestTag;
    if (tag == null) return null;
    for (final r in releases) {
      if (r.tagName == tag) return r;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'format': 1,
    'fetched_at': fetchedAt.toUtc().toIso8601String(),
    'releases': releases.map((r) => r.toJson()).toList(growable: false),
    if (latestManifestRaw != null) 'latest_manifest_raw': latestManifestRaw,
    if (latestManifestTag != null) 'latest_manifest_tag': latestManifestTag,
  };

  static ReleaseSnapshot? tryParse(
    String raw, {
    String repo = defaultGitHubReleasesRepo,
  }) {
    try {
      if (raw.length > 4 * 1024 * 1024) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = decoded.cast<String, dynamic>();
      if ((map['format'] as num?)?.toInt() != 1) return null;
      final fetched = DateTime.tryParse((map['fetched_at'] ?? '').toString())
          ?.toUtc();
      if (fetched == null) return null;
      final rawReleases = map['releases'];
      if (rawReleases is! List) return null;
      final releases = <ReleaseInfo>[];
      for (final item in rawReleases.take(50)) {
        try {
          final release = ReleaseInfo.tryParse(item, repo: repo);
          if (release != null) releases.add(release);
        } catch (_) {
          // Skip malformed cache entries.
        }
      }
      final rawManifest = map['latest_manifest_raw']?.toString();
      UpdateManifest? manifest;
      if (rawManifest != null) {
        manifest = UpdateManifest.tryParse(rawManifest);
      }
      final manifestTag = map['latest_manifest_tag']?.toString();
      return ReleaseSnapshot(
        releases: List<ReleaseInfo>.unmodifiable(releases),
        fetchedAt: fetched,
        latestManifest: manifest,
        latestManifestRaw: manifest == null ? null : rawManifest,
        latestManifestTag: manifest == null ? null : manifestTag,
      );
    } catch (_) {
      return null;
    }
  }
}

class ReleaseFetchResult {
  const ReleaseFetchResult._({this.snapshot, this.error});

  const ReleaseFetchResult.success(ReleaseSnapshot snapshot)
    : this._(snapshot: snapshot);
  const ReleaseFetchResult.failure(String error) : this._(error: error);

  final ReleaseSnapshot? snapshot;
  final String? error;

  bool get ok => snapshot != null;
}

/// Fetches public GitHub Releases metadata + the newest `docradar_update.json`
/// manifest, validates all URLs/types and caches the result locally.
class ReleaseService {
  ReleaseService({
    UpdateTransport? transport,
    this.repo = defaultGitHubReleasesRepo,
    this.timeout = const Duration(seconds: 15),
  }) : transport = transport ?? HttpUpdateTransport();

  final UpdateTransport transport;
  final String repo;
  final Duration timeout;

  static const int _maxReleasesJsonBytes = 2 * 1024 * 1024;
  static const int _maxManifestBytes = 256 * 1024;

  Uri get apiReleasesUri =>
      Uri.https('api.github.com', '/repos/$repo/releases', {'per_page': '30'});

  static const Map<String, String> _githubHeaders = {
    'accept': 'application/vnd.github+json',
    'x-github-api-version': '2022-11-28',
  };

  Future<ReleaseFetchResult> fetchReleases() async {
    try {
      final res = await transport.fetch(
        apiReleasesUri,
        headers: _githubHeaders,
        maxBytes: _maxReleasesJsonBytes,
        timeout: timeout,
      );
      Object? decoded;
      try {
        decoded = jsonDecode(res.text);
      } catch (_) {
        return const ReleaseFetchResult.failure(
          'GitHub вернул некорректный список релизов.',
        );
      }
      if (decoded is! List) {
        return const ReleaseFetchResult.failure(
          'GitHub вернул неожиданный формат списка релизов.',
        );
      }
      final releases = <ReleaseInfo>[];
      for (final item in decoded.take(30)) {
        try {
          final release = ReleaseInfo.tryParse(item, repo: repo);
          if (release != null && !release.draft) releases.add(release);
        } catch (_) {
          // Skip a malformed release entry instead of failing the whole list.
        }
      }
      releases.sort((a, b) {
        final da = a.effectiveDate;
        final db = b.effectiveDate;
        if (da != null && db != null && da != db) return db.compareTo(da);
        return b.tagName.compareTo(a.tagName);
      });

      // Resolve manifests for the newest releases (and always auto-latest).
      final candidates = <ReleaseInfo>[];
      for (final r in releases) {
        if (candidates.length >= 5) break;
        if (r.manifestAsset != null) candidates.add(r);
      }
      for (final r in releases) {
        if (r.isAutoLatest &&
            r.manifestAsset != null &&
            !candidates.contains(r)) {
          if (candidates.length >= 6) candidates.removeLast();
          candidates.add(r);
        }
      }

      UpdateManifest? bestManifest;
      String? bestRaw;
      String? bestTag;
      String? manifestError;
      for (final release in candidates) {
        final asset = release.manifestAsset;
        if (asset == null) continue;
        try {
          final uri = Uri.parse(asset.downloadUrl);
          final fetched = await transport.fetch(
            uri,
            headers: _githubHeaders,
            maxBytes: _maxManifestBytes,
            timeout: timeout,
          );
          final raw = fetched.text;
          final manifest = UpdateManifest.tryParse(raw);
          if (manifest == null) {
            manifestError ??= 'Манифест релиза ${release.tagName} повреждён.';
            continue;
          }
          if (bestManifest == null || _manifestNewer(manifest, bestManifest)) {
            bestManifest = manifest;
            bestRaw = raw;
            bestTag = release.tagName;
          }
        } catch (e) {
          manifestError ??= HttpUpdateTransport.friendlyError(e);
        }
      }

      return ReleaseFetchResult.success(
        ReleaseSnapshot(
          releases: List<ReleaseInfo>.unmodifiable(releases),
          fetchedAt: DateTime.now().toUtc(),
          latestManifest: bestManifest,
          latestManifestRaw: bestRaw,
          latestManifestTag: bestTag,
          manifestError: manifestError,
        ),
      );
    } catch (e) {
      return ReleaseFetchResult.failure(HttpUpdateTransport.friendlyError(e));
    }
  }

  static bool _manifestNewer(UpdateManifest a, UpdateManifest b) {
    final cmp = _compareVersions(a.version, b.version);
    if (cmp != 0) return cmp > 0;
    if (a.buildNumber != b.buildNumber) return a.buildNumber > b.buildNumber;
    final da = a.releasedAt;
    final db = b.releasedAt;
    if (da != null && db != null && da != db) return da.isAfter(db);
    return false;
  }

  ReleaseSnapshot? loadCache(File file) {
    try {
      if (!file.existsSync()) return null;
      if (file.lengthSync() > 4 * 1024 * 1024) return null;
      return ReleaseSnapshot.tryParse(file.readAsStringSync(), repo: repo);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCache(File file, ReleaseSnapshot snapshot) async {
    File? tmp;
    try {
      file.parent.createSync(recursive: true);
      tmp = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
      // Small public metadata file: write synchronously so callers never race
      // with teardown/lock cleanup on Windows.
      tmp.writeAsStringSync(jsonEncode(snapshot.toJson()), flush: true);
      if (file.existsSync()) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
      tmp.renameSync(file.path);
      tmp = null;
    } catch (_) {
      // Cache is a convenience; failures must never break the UI.
    } finally {
      try {
        if (tmp != null && tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
    }
  }

  /// Downloads a release asset into [target] with size/hash verification.
  Future<int> downloadAsset({
    required ReleaseAsset asset,
    required File target,
    int? expectedSha256Size,
    String? expectedSha256,
    void Function(int received, int? total)? onProgress,
  }) async {
    final uri = Uri.parse(asset.downloadUrl);
    if (!UpdateUrlPolicy.isValidGitHubAssetUrl(uri, repo, asset.name)) {
      throw UpdateHttpException('Недопустимая ссылка на файл релиза.');
    }
    final cap = expectedSha256Size != null && expectedSha256Size > 0
        ? expectedSha256Size
        : (asset.sizeBytes > 0 ? asset.sizeBytes : maxUpdatePackageBytes);
    final maxBytes = cap > maxUpdatePackageBytes ? maxUpdatePackageBytes : cap;
    final received = await transport.download(
      uri,
      target,
      headers: _githubHeaders,
      maxBytes: maxBytes,
      expectedTotal: cap,
      onProgress: onProgress,
      timeout: const Duration(seconds: 30),
    );
    if (asset.sizeBytes > 0 &&
        received != asset.sizeBytes &&
        expectedSha256Size == null) {
      throw UpdateHttpException(
        'Размер скачанного файла не совпадает с данными GitHub.',
      );
    }
    if (expectedSha256 != null) {
      final hash = await sha256OfFile(target);
      if (hash != expectedSha256.toLowerCase()) {
        try {
          target.deleteSync();
        } catch (_) {}
        throw UpdateHttpException(
          'SHA-256 скачанного файла не совпадает с манифестом обновления.',
        );
      }
    }
    return received;
  }
}

/// Compares dotted version names (pre-release suffixes ignored).
int _compareVersions(String a, String b) {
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

/// Computes SHA-256 of [file] in a background isolate.
Future<String> sha256OfFile(File file) async {
  final path = file.path;
  return Isolate.run(() async {
    final digest = await sha256.bind(File(path).openRead()).first;
    return digest.toString();
  });
}
