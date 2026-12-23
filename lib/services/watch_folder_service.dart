import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/utils/safe_log.dart';

/// Watches a desktop folder (e.g. "Сканы" or "Загрузки") and hands new files
/// to the encrypted vault. After a successful encrypted import the source is
/// moved to an `_imported` subfolder or deleted (never the reverse order).
class WatchFolderService {
  StreamSubscription<FileSystemEvent>? _sub;
  final Set<String> _pending = <String>{};
  Timer? _debounce;
  String? _folderPath;
  String _action = 'move';
  Future<bool> Function(File file)? _onFile;
  bool _busy = false;

  bool get isRunning => _sub != null;
  String? get folderPath => _folderPath;

  static const supportedExtensions = {
    '.pdf',
    '.jpg',
    '.jpeg',
    '.png',
    '.tif',
    '.tiff',
    '.webp',
    '.bmp',
    '.docx',
    '.xlsx',
    '.txt',
    '.rtf',
    '.odt',
    '.csv',
    '.eml',
    '.sig',
    '.p7s',
  };

  static bool isSupported(File file) {
    final name = p.basename(file.path);
    if (name.startsWith(r'~$') || name.startsWith('.')) return false;
    return supportedExtensions.contains(p.extension(name).toLowerCase());
  }

  Future<void> start({
    required String folderPath,
    required Future<bool> Function(File file) onFile,
    String action = 'move',
  }) async {
    await stop();
    final dir = Directory(folderPath);
    if (!dir.existsSync()) {
      try {
        dir.createSync(recursive: true);
      } catch (e) {
        SafeLog.warn(
          'Watch folder create failed: ${e.runtimeType}',
          name: 'watch',
        );
        return;
      }
    }
    _folderPath = folderPath;
    _action = action;
    _onFile = onFile;
    try {
      _sub = dir
          .watch(
            events:
                FileSystemEvent.create |
                FileSystemEvent.modify |
                FileSystemEvent.move,
            recursive: false,
          )
          .listen(
            (event) {
              if (event.path.isNotEmpty) {
                final file = File(event.path);
                if (!isSupported(file)) return;
                _pending.add(file.path);
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 1200), _drain);
              }
            },
            onError: (Object e) {
              SafeLog.warn(
                'Watch folder stream error: ${e.runtimeType}',
                name: 'watch',
              );
            },
          );
    } catch (e) {
      SafeLog.warn(
        'Watch folder start failed: ${e.runtimeType}',
        name: 'watch',
      );
      _sub = null;
      return;
    }
    // Pick up files that were already waiting in the folder when the watch
    // started (or arrived while the app was closed).
    unawaited(scanNow());
  }

  /// One-shot scan of the watched folder.
  Future<void> scanNow() async {
    final folder = _folderPath;
    if (folder == null) return;
    try {
      final dir = Directory(folder);
      if (!dir.existsSync()) return;
      for (final e in dir.listSync(followLinks: false)) {
        if (e is File && isSupported(e)) {
          _pending.add(e.path);
        }
      }
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), _drain);
    } catch (e) {
      SafeLog.warn('Watch folder scan failed: ${e.runtimeType}', name: 'watch');
    }
  }

  Future<void> _drain() async {
    if (_busy) return;
    _busy = true;
    try {
      while (_pending.isNotEmpty) {
        final path = _pending.first;
        _pending.remove(path);
        final file = File(path);
        if (!file.existsSync() || !isSupported(file)) continue;
        final sizeBefore = file.lengthSync();
        if (sizeBefore == 0) continue;
        // Wait for the writer to finish (two stable size probes).
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (!file.existsSync()) continue;
        if (file.lengthSync() != sizeBefore) {
          _pending.add(path);
          await Future<void>.delayed(const Duration(milliseconds: 600));
          continue;
        }
        var consumed = false;
        try {
          consumed = await _onFile?.call(file) ?? false;
        } catch (e) {
          SafeLog.warn(
            'Watch folder import failed: ${e.runtimeType}',
            name: 'watch',
          );
        }
        if (consumed) await _disposeSource(file);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _disposeSource(File file) async {
    try {
      if (_action == 'keep') return;
      if (_action == 'delete') {
        if (file.existsSync()) await file.delete();
        return;
      }
      final folder = _folderPath;
      if (folder == null) return;
      final doneDir = Directory(p.join(folder, '_imported'));
      if (!doneDir.existsSync()) doneDir.createSync(recursive: true);
      var target = File(p.join(doneDir.path, p.basename(file.path)));
      if (target.existsSync()) {
        final base = p.basenameWithoutExtension(file.path);
        final ext = p.extension(file.path);
        target = File(
          p.join(
            doneDir.path,
            '${base}_${DateTime.now().millisecondsSinceEpoch}$ext',
          ),
        );
      }
      await file.rename(target.path);
    } catch (e) {
      SafeLog.warn(
        'Watch folder post-import move failed: ${e.runtimeType}',
        name: 'watch',
      );
    }
  }

  Future<void> stop() async {
    _debounce?.cancel();
    _debounce = null;
    _pending.clear();
    final sub = _sub;
    _sub = null;
    _folderPath = null;
    _onFile = null;
    try {
      await sub?.cancel();
    } catch (_) {}
  }
}
