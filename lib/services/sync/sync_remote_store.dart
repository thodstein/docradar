import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:webdav_client/webdav_client.dart' as dav;

import '../../core/sync/sync_auth.dart';

class SyncFolderException implements Exception {
  const SyncFolderException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Minimal remote storage used by the encrypted sync folder transport
/// (`SyncFolderTransport`). Implementations store only ciphertext:
/// `deltas/<device_id>/<hlc>.drdelta`, `blobs/<uuid>.enc` and
/// `vault_manifest.json`.
abstract class SyncRemoteStore {
  /// Stable key under which the local transport cursor ("published" HLC and
  /// the list of applied delta files) is persisted.
  String get stateKey;

  /// Creates the directory layout (`deltas/<deviceId>`, `blobs`).
  Future<void> prepare(String deviceId);

  /// Reads a UTF-8 text file, or `null` when it does not exist.
  Future<String?> readText(String relPath);

  /// Reads a file, or `null` when it does not exist / cannot be fetched.
  Future<Uint8List?> readBytes(String relPath);

  Future<bool> exists(String relPath);

  Future<void> putBytes(String relPath, Uint8List bytes);

  Future<void> putFile(String relPath, File source);

  /// Root-relative paths (`deltas/<device>/<file>.drdelta`) of all delta files
  /// from devices other than [ownDeviceId], sorted lexicographically.
  Future<List<String>> listDeltaFiles(String ownDeviceId);
}

/// Local / network-drive folder shared through Syncthing, NAS or a cloud
/// drive client (the cloud sees only encrypted files).
class LocalDirSyncStore implements SyncRemoteStore {
  LocalDirSyncStore(this.folder);

  final Directory folder;

  @override
  String get stateKey => p.normalize(folder.absolute.path).toLowerCase();

  File _file(String relPath) =>
      File(p.joinAll([folder.path, ...relPath.split('/')]));

  @override
  Future<void> prepare(String deviceId) async {
    folder.createSync(recursive: true);
    Directory(p.join(folder.path, 'deltas', deviceId))
        .createSync(recursive: true);
    Directory(p.join(folder.path, 'blobs')).createSync(recursive: true);
  }

  @override
  Future<String?> readText(String relPath) async {
    final f = _file(relPath);
    if (!f.existsSync()) return null;
    return f.readAsString();
  }

  @override
  Future<Uint8List?> readBytes(String relPath) async {
    final f = _file(relPath);
    if (!f.existsSync()) return null;
    return f.readAsBytes();
  }

  @override
  Future<bool> exists(String relPath) async => _file(relPath).existsSync();

  @override
  Future<void> putBytes(String relPath, Uint8List bytes) async {
    final target = _file(relPath);
    target.parent.createSync(recursive: true);
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    if (target.existsSync()) await target.delete();
    await tmp.rename(target.path);
  }

  @override
  Future<void> putFile(String relPath, File source) async {
    final target = _file(relPath);
    target.parent.createSync(recursive: true);
    final tmp = File('${target.path}.tmp');
    await source.copy(tmp.path);
    if (target.existsSync()) await target.delete();
    await tmp.rename(target.path);
  }

  @override
  Future<List<String>> listDeltaFiles(String ownDeviceId) async {
    final deltasRoot = Directory(p.join(folder.path, 'deltas'));
    if (!deltasRoot.existsSync()) return const [];
    final out = <String>[];
    for (final devDir in deltasRoot.listSync(followLinks: false)) {
      if (devDir is! Directory) continue;
      final devName = p.basename(devDir.path);
      if (devName == ownDeviceId) continue;
      for (final e in devDir.listSync(followLinks: false)) {
        if (e is File && e.path.toLowerCase().endsWith('.drdelta')) {
          out.add('deltas/$devName/${p.basename(e.path)}');
        }
      }
    }
    out.sort();
    return out;
  }

}

/// WebDAV, Yandex.Disk/Google Drive WebDAV gateways, etc.). All files written
/// to the server are ciphertext produced by the same envelope format as the
/// local folder transport, so the provider sees neither document names nor
/// metadata.
class WebDavSyncStore implements SyncRemoteStore {
  WebDavSyncStore({
    required String url,
    required String user,
    required String password,
    String folder = 'docradar-sync',
    dav.Client? client,
  }) : url = url.trim(),
       user = user.trim(),
       folder = folder.trim().replaceAll(RegExp(r'^/+|/+$'), ''),
       _client = client ?? _createClient(url.trim(), user.trim(), password);

  final String url;
  final String user;

  /// Remote directory under which the encrypted sync data is stored.
  final String folder;
  final dav.Client _client;
  final Map<String, List<dav.File>> _dirCache = {};
  final Set<String> _createdDirs = {};
  bool _pinged = false;

  static dav.Client _createClient(String url, String user, String password) {
    final client = dav.newClient(
      url,
      user: user,
      password: password,
      debug: false,
    );
    client.setConnectTimeout(15000);
    client.setSendTimeout(120000);
    client.setReceiveTimeout(120000);
    return client;
  }

  String get _root => folder.isEmpty ? '' : '/$folder';

  String _remote(String relPath) => '$_root/$relPath';

  @override
  String get stateKey =>
      'webdav:${SyncAuth.sha256Hex(utf8.encode('$url\n$user\n$folder'))}';

  String? _parentRel(String relPath) {
    final index = relPath.lastIndexOf('/');
    return index < 0 ? null : relPath.substring(0, index);
  }

  String _entryName(dav.File f) {
    final name = f.name;
    if (name != null && name.isNotEmpty) return name;
    final path = (f.path ?? '').replaceAll(RegExp(r'/+$'), '');
    final slash = path.lastIndexOf('/');
    return slash < 0 ? path : path.substring(slash + 1);
  }

  String _dirPath(String relDir) {
    final remote = relDir.isEmpty ? _root : _remote(relDir);
    if (remote.isEmpty) return '/';
    return remote.startsWith('/') ? remote : '/$remote';
  }

  Future<void> _ensureDir(String relDir) async {
    final normalized = _dirPath(relDir);
    if (normalized == '/') return;
    if (_createdDirs.contains(normalized)) return;
    await _client.mkdirAll(normalized);
    _createdDirs.add(normalized);
  }

  Future<List<dav.File>> _list(String relDir) async {
    final normalized = _dirPath(relDir);
    final cached = _dirCache[normalized];
    if (cached != null) return cached;
    final files = await _client.readDir(normalized);
    _dirCache[normalized] = files;
    return files;
  }

  @override
  Future<void> prepare(String deviceId) async {
    try {
      if (!_pinged) {
        await _client.ping();
        _pinged = true;
      }
      await _ensureDir('');
      await _ensureDir('deltas');
      await _ensureDir('blobs');
      await _ensureDir('deltas/$deviceId');
      _dirCache.clear();
    } catch (_) {
      throw const SyncFolderException(
        'WebDAV: не удалось подготовить папку синхронизации. Проверьте адрес, логин и пароль в разделе «Резервные копии».',
      );
    }
  }

  @override
  Future<String?> readText(String relPath) async {
    final bytes = await readBytes(relPath);
    if (bytes == null) return null;
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return null;
    }
  }

  static bool _isNotFound(Object error) {
    try {
      final dynamic e = error;
      final dynamic response = e.response;
      final dynamic status = response?.statusCode;
      return status is int && status == 404;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Uint8List?> readBytes(String relPath) async {
    try {
      final list = await _client.read(_remote(relPath));
      return Uint8List.fromList(list);
    } catch (e) {
      if (_isNotFound(e)) return null;
      throw const SyncFolderException(
        'WebDAV: ошибка чтения файла синхронизации. Проверьте сеть и сервер.',
      );
    }
  }

  @override
  Future<bool> exists(String relPath) async {
    final parent = _parentRel(relPath) ?? '';
    final name = relPath.contains('/')
        ? relPath.substring(relPath.lastIndexOf('/') + 1)
        : relPath;
    try {
      final items = await _list(parent);
      return items.any((f) => f.isDir != true && _entryName(f) == name);
    } catch (e) {
      if (_isNotFound(e)) return false;
      throw const SyncFolderException(
        'WebDAV: ошибка проверки наличия файла. Проверьте сеть и сервер.',
      );
    }
  }

  @override
  Future<void> putBytes(String relPath, Uint8List bytes) async {
    final parent = _parentRel(relPath) ?? '';
    await _ensureDir(parent);
    await _client.write(_remote(relPath), bytes);
    _dirCache.remove(_dirPath(parent));
  }

  @override
  Future<void> putFile(String relPath, File source) async {
    final parent = _parentRel(relPath) ?? '';
    await _ensureDir(parent);
    await _client.writeFromFile(source.path, _remote(relPath));
    _dirCache.remove(_dirPath(parent));
  }

  @override
  Future<List<String>> listDeltaFiles(String ownDeviceId) async {
    final out = <String>[];
    List<dav.File> devices;
    try {
      devices = await _list('deltas');
    } catch (e) {
      if (_isNotFound(e)) return const [];
      throw const SyncFolderException(
        'WebDAV: ошибка чтения списка изменений. Проверьте сеть и сервер.',
      );
    }
    for (final d in devices) {
      if (d.isDir == false) continue;
      final name = _entryName(d);
      if (name.isEmpty || name == ownDeviceId) continue;
      List<dav.File> files;
      try {
        files = await _list('deltas/$name');
      } catch (e) {
        if (_isNotFound(e)) continue;
        throw const SyncFolderException(
          'WebDAV: ошибка чтения списка изменений устройства.',
        );
      }
      for (final f in files) {
        if (f.isDir == true) continue;
        final fn = _entryName(f);
        if (fn.toLowerCase().endsWith('.drdelta')) out.add('deltas/$name/$fn');
      }
    }
    out.sort();
    return out;
  }

  /// Runs a full non-destructive WebDAV diagnostic:
  /// PROPFIND/ping -> MKCOL -> PUT+GET byte-for-byte -> DELETE cleanup.
  Future<WebDavDiagnosticReport> runDiagnostic() async {
    final steps = <WebDavDiagnosticStep>[];
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final probeDir = _dirPath('.docradar_diag_$stamp');
    final probeFile = '$probeDir/probe.bin';
    final probeBytes = Uint8List.fromList(utf8.encode('docradar-probe-$stamp'));

    String friendly(Object e) {
      final raw = e.toString();
      if (raw.contains('401')) return 'HTTP 401: неверный логин или пароль приложения.';
      if (raw.contains('403')) return 'HTTP 403: нет прав доступа к папке.';
      if (raw.contains('405')) return 'HTTP 405: метод не разрешён (проверьте WebDAV-шлюз).';
      if (raw.contains('Handshake') || raw.contains('CERTIFICATE')) {
        return 'Ошибка TLS/сертификата: проверьте HTTPS-адрес сервера.';
      }
      return raw.length > 160 ? '${raw.substring(0, 160)}…' : raw;
    }

    // 1. Connectivity & auth (ping / list root).
    try {
      await _client.ping();
      await _client.readDir(_dirPath(''));
      steps.add(
        const WebDavDiagnosticStep(
          name: 'Подключение и авторизация (PROPFIND)',
          ok: true,
          message: 'Сервер ответил и каталог доступен для чтения.',
        ),
      );
    } catch (e) {
      steps.add(
        WebDavDiagnosticStep(
          name: 'Подключение и авторизация (PROPFIND)',
          ok: false,
          message: friendly(e),
        ),
      );
      return WebDavDiagnosticReport(steps: steps);
    }

    // 2. MKCOL probe directory.
    try {
      await _client.mkdirAll(probeDir);
      steps.add(
        const WebDavDiagnosticStep(
          name: 'Создание каталога (MKCOL)',
          ok: true,
          message: 'Права на создание папок подтверждены.',
        ),
      );
    } catch (e) {
      steps.add(
        WebDavDiagnosticStep(
          name: 'Создание каталога (MKCOL)',
          ok: false,
          message: friendly(e),
        ),
      );
      return WebDavDiagnosticReport(steps: steps);
    }

    // 3. PUT + GET round-trip.
    try {
      await _client.write(probeFile, probeBytes);
      final back = await _client.read(probeFile);
      final match = utf8.decode(back) == utf8.decode(probeBytes);
      steps.add(
        WebDavDiagnosticStep(
          name: 'Запись и чтение файла (PUT/GET)',
          ok: match,
          message: match
              ? 'Байты совпали 100%.'
              : 'Полученные данные отличаются от отправленных.',
        ),
      );
    } catch (e) {
      steps.add(
        WebDavDiagnosticStep(
          name: 'Запись и чтение файла (PUT/GET)',
          ok: false,
          message: friendly(e),
        ),
      );
    }

    // 4. DELETE cleanup.
    try {
      await _client.removeAll(probeDir);
      steps.add(
        const WebDavDiagnosticStep(
          name: 'Очистка тестовых файлов (DELETE)',
          ok: true,
          message: 'Тестовая папка удалена.',
        ),
      );
    } catch (e) {
      steps.add(
        WebDavDiagnosticStep(
          name: 'Очистка тестовых файлов (DELETE)',
          ok: false,
          message: friendly(e),
        ),
      );
    }

    return WebDavDiagnosticReport(steps: steps);
  }
}

class WebDavDiagnosticStep {
  const WebDavDiagnosticStep({
    required this.name,
    required this.ok,
    required this.message,
  });

  final String name;
  final bool ok;
  final String message;
}

class WebDavDiagnosticReport {
  const WebDavDiagnosticReport({required this.steps});

  final List<WebDavDiagnosticStep> steps;
  bool get ok => steps.isNotEmpty && steps.every((s) => s.ok);
  String get summary => ok
      ? 'WebDAV полностью готов к синхронизации (${steps.length}/${steps.length} проверок пройдено).'
      : 'Проверка WebDAV выявила проблемы (${steps.where((s) => s.ok).length}/${steps.length}).';
}
