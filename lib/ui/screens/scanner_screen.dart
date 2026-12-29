import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/scope.dart';
import '../../core/ocr/scan_filters.dart';
import '../../core/utils/dr_date.dart';
import '../../core/utils/safe_log.dart';
import '../../services/document_scanner_service.dart';
import '../../services/pdf_render_service.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

/// A page stored in memory during the scanner session. [original] is the
/// normalized capture (EXIF-oriented, capped) so every filter/rotation/crop
/// change can be rendered non-destructively from the source.
class _ScanPage {
  _ScanPage({
    required this.id,
    required this.original,
    required this.options,
    required this.rendered,
  });

  final int id;
  final ScanPageResult original;
  ScanPageOptions options;
  ScanPageResult rendered;
}

enum _PageAction {
  rotateLeft,
  moveLeft,
  moveRight,
  crop,
  perspective,
  splitSpread,
  delete,
}

/// Built-in offline multi-page scanner: capture pages with the camera or pick
/// images/files/clipboard, apply one of the document filters, rotate, crop,
/// reorder and remove pages, then save everything as one encrypted PDF in the
/// Inbox, the registry or a specific card. All processing happens in isolates
/// and no plaintext file survives the flow — the temporary PDF directory lives
/// inside `vault/tmp` and is deleted in `finally`.
class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key, this.attachToDocId, this.initialImages});

  /// When set, the assembled PDF is attached to this document instead of
  /// being imported into the Inbox.
  final String? attachToDocId;

  /// Optional initial images (used by tests and deep-link/share flows).
  final List<Uint8List>? initialImages;

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  final DocumentScannerService _scanner = DocumentScannerService();
  final List<_ScanPage> _pages = [];
  final _titleController = TextEditingController();
  int _nextId = 1;

  ScanFilterMode _filter = ScanFilterMode.bw;
  ScanPdfPreset _pdfPreset = ScanPdfPreset.standard;
  bool _batchCapture = false;
  bool _autoAssignAsn = false;
  bool _autoCrop = true;
  bool _autoStraighten = true;
  bool _toInbox = true;

  bool _busy = false;
  bool _batch = false;
  bool _capturing = false;
  bool _saving = false;
  bool _cancelRequested = false;
  bool _saved = false;
  int _progressDone = 0;
  int _progressTotal = 0;
  String _progressLabel = '';
  String? _message;
  bool _error = false;
  int? _undoIndex;
  _ScanPage? _undoPage;
  bool _defaultsLoaded = false;
  bool _cacheRootResolved = false;
  String? _appCacheRoot;

  bool get _working => _busy || _capturing || _saving;

  bool get _cameraSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool get _isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  @override
  void initState() {
    super.initState();
    _titleController.text = _defaultTitle();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_defaultsLoaded) return;
    _defaultsLoaded = true;
    final controller = AppScope.read(context);
    final s = controller.settings;
    _filter = ScanFilterModeX.parse(s.scanDefaultFilter);
    _autoCrop = s.scanAutoCrop;
    _autoStraighten = s.scanAutoStraighten;
    final initial = widget.initialImages;
    if (initial != null && initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_addRawImages(initial));
      });
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  String _defaultTitle() {
    final now = DateTime.now();
    return 'Скан ${twoDigits(now.day)}.${twoDigits(now.month)}.${now.year} '
        '${twoDigits(now.hour)}-${twoDigits(now.minute)}';
  }

  static String _safeFileStem(String raw) {
    var s = raw
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001F]'), '_')
        .replaceAll(RegExp(r'[. ]+$'), '');
    if (s.isEmpty) s = 'Скан документа';
    if (s.length > 80) s = s.substring(0, 80).trim();
    return s.isEmpty ? 'Скан документа' : s;
  }

  ScanPageOptions _currentOptions() => ScanPageOptions(
    filter: _filter,
    autoCrop: _autoCrop,
    autoStraighten: _autoStraighten,
  );

  static const int _maxPages = 30;

  Future<String?> _resolveCacheRoot() async {
    if (_cacheRootResolved) return _appCacheRoot;
    _cacheRootResolved = true;
    // Only mobile app cache copies may be cleaned; on desktop gallery/files
    // return real user files, so never delete anything there.
    if (!_cameraSupported) {
      _appCacheRoot = null;
      return null;
    }
    try {
      _appCacheRoot = (await getApplicationCacheDirectory()).path;
    } catch (_) {
      _appCacheRoot = null;
    }
    return _appCacheRoot;
  }

  Future<void> _deletePickedSource(
    XFile x, {
    required String? cacheRoot,
    required bool fromCamera,
  }) async {
    final path = x.path;
    if (path.isEmpty) return;
    if (!DocumentScannerService.shouldDeletePickedSource(
      path: path,
      appCacheRoot: cacheRoot,
      fromCamera: fromCamera,
      allowCacheCleanup: _cameraSupported,
    )) {
      return;
    }
    try {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    } catch (_) {}
  }

  void _say(String text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _error = error;
    });
  }

  void _finishBatchMessage(
    int added,
    int failed,
    bool cancelled, {
    List<String> failedNames = const [],
    bool limitReached = false,
  }) {
    if (!mounted) return;
    String suffix = '';
    if (failedNames.isNotEmpty) {
      final shown = failedNames.take(3).join(', ');
      final rest = failedNames.length > 3
          ? ' и ещё ${failedNames.length - 3}'
          : '';
      suffix = ' Пропущены: $shown$rest.';
    }
    if (limitReached) {
      suffix += ' Достигнут лимит страниц ($_maxPages).';
    }
    setState(() {
      if (cancelled) {
        _message = 'Обработка отменена. Добавлено страниц: $added.$suffix';
        _error = false;
      } else if (added == 0) {
        _message =
            'Не удалось обработать выбранные изображения${failed > 0 ? ' (пропущено: $failed)' : ''}.$suffix';
        _error = true;
      } else {
        _message =
            'Добавлено страниц: $added${failed > 0 ? ' · пропущено: $failed' : ''}. '
            'Всего: ${_pages.length}.$suffix';
        _error = false;
      }
    });
  }

  Future<void> _addPicked(
    List<XFile> picked, {
    required bool fromCamera,
  }) async {
    if (picked.isEmpty) return;
    if (!mounted || _working) {
      final cacheRoot = await _resolveCacheRoot();
      for (final x in picked) {
        await _deletePickedSource(
          x,
          cacheRoot: cacheRoot,
          fromCamera: fromCamera,
        );
      }
      return;
    }
    final options = _currentOptions();
    final cacheRoot = await _resolveCacheRoot();
    if (!mounted) {
      for (final x in picked) {
        await _deletePickedSource(
          x,
          cacheRoot: cacheRoot,
          fromCamera: fromCamera,
        );
      }
      return;
    }
    setState(() {
      _busy = true;
      _batch = true;
      _cancelRequested = false;
      _progressDone = 0;
      _progressTotal = picked.length;
      _progressLabel = 'Обработка страниц';
      _message = null;
      _error = false;
    });
    var added = 0;
    var failed = 0;
    var cancelled = false;
    var limitReached = false;
    var nextIndex = 0;
    final failedNames = <String>[];
    try {
      for (var i = 0; i < picked.length; i++) {
        nextIndex = i;
        if (_cancelRequested) {
          cancelled = true;
          break;
        }
        if (_pages.length >= _maxPages) {
          limitReached = true;
          break;
        }
        final x = picked[i];
        final name = x.name.isEmpty ? 'изображение ${i + 1}' : x.name;
        if (mounted) {
          setState(() {
            _progressLabel = 'Страница ${i + 1} из ${picked.length}: $name';
          });
        }
        Uint8List? bytes;
        try {
          bytes = await x.readAsBytes();
        } catch (_) {
          bytes = null;
        } finally {
          await _deletePickedSource(
            x,
            cacheRoot: cacheRoot,
            fromCamera: fromCamera,
          );
          nextIndex = i + 1;
        }
        if (bytes == null || bytes.isEmpty) {
          failed++;
          failedNames.add(name);
        } else {
          try {
            final prepared = await _scanner.preparePage(
              bytes,
              options: options,
            );
            if (prepared.rendered.isValid) {
              if (!mounted) return;
              setState(() {
                _pages.add(
                  _ScanPage(
                    id: _nextId++,
                    original: prepared.original,
                    options: options,
                    rendered: prepared.rendered,
                  ),
                );
                _undoPage = null;
                _undoIndex = null;
                _saved = false;
                added++;
              });
            } else {
              failed++;
              failedNames.add(name);
            }
          } catch (_) {
            failed++;
            failedNames.add(name);
          }
        }
        if (mounted) setState(() => _progressDone = i + 1);
      }
      _finishBatchMessage(
        added,
        failed,
        cancelled,
        failedNames: failedNames,
        limitReached: limitReached,
      );
    } finally {
      // Remove app-owned cache copies that were not processed (cancel/limit/
      // unmount); user files on desktop are never touched by this policy.
      for (var j = nextIndex; j < picked.length; j++) {
        await _deletePickedSource(
          picked[j],
          cacheRoot: cacheRoot,
          fromCamera: fromCamera,
        );
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _batch = false;
          _progressDone = 0;
          _progressTotal = 0;
        });
      }
    }
  }

  Future<void> _addRawImages(List<Uint8List> images) async {
    if (images.isEmpty || !mounted || _working) return;
    final options = _currentOptions();
    setState(() {
      _busy = true;
      _batch = true;
      _cancelRequested = false;
      _progressDone = 0;
      _progressTotal = images.length;
      _progressLabel = 'Обработка страниц';
      _message = null;
      _error = false;
    });
    var added = 0;
    var failed = 0;
    var cancelled = false;
    var limitReached = false;
    final failedNames = <String>[];
    try {
      for (var i = 0; i < images.length; i++) {
        if (_cancelRequested) {
          cancelled = true;
          break;
        }
        if (_pages.length >= _maxPages) {
          limitReached = true;
          break;
        }
        if (mounted) {
          setState(() {
            _progressLabel = 'Страница ${i + 1} из ${images.length}';
          });
        }
        try {
          final prepared = await _scanner.preparePage(
            images[i],
            options: options,
          );
          if (prepared.rendered.isValid) {
            if (!mounted) return;
            setState(() {
              _pages.add(
                _ScanPage(
                  id: _nextId++,
                  original: prepared.original,
                  options: options,
                  rendered: prepared.rendered,
                ),
              );
              _undoPage = null;
              _undoIndex = null;
              _saved = false;
              added++;
            });
          } else {
            failed++;
            failedNames.add('изображение ${i + 1}');
          }
        } catch (_) {
          failed++;
          failedNames.add('изображение ${i + 1}');
        }
        if (mounted) setState(() => _progressDone = i + 1);
      }
      _finishBatchMessage(
        added,
        failed,
        cancelled,
        failedNames: failedNames,
        limitReached: limitReached,
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _batch = false;
          _progressDone = 0;
          _progressTotal = 0;
        });
      }
    }
  }

  Future<void> _capture() async {
    if (_capturing || _working) return;
    if (!_cameraSupported) {
      _say(
        'Камера доступна в мобильной версии DocRadar. На компьютере используйте «Галерею», «Файлы» или «Из буфера».',
      );
      return;
    }
    setState(() => _capturing = true);
    try {
      final picker = ImagePicker();
      final x = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 95,
        maxWidth: DocumentScannerService.maxCapturedDimension.toDouble(),
        preferredCameraDevice: CameraDevice.rear,
      );
      if (!mounted) {
        if (x != null) {
          final cacheRoot = await _resolveCacheRoot();
          await _deletePickedSource(x, cacheRoot: cacheRoot, fromCamera: true);
        }
        return;
      }
      setState(() => _capturing = false);
      if (x != null) {
        await _addPicked([x], fromCamera: true);
        if (_batchCapture && mounted && !_working) {
          unawaited(_capture());
        }
      }
    } catch (e) {
      SafeLog.warn('Scanner capture failed: ${e.runtimeType}', name: 'scan');
      _say(
        'Не удалось сделать снимок. Проверьте разрешение на камеру и попробуйте ещё раз.',
        error: true,
      );
    } finally {
      if (mounted && _capturing) setState(() => _capturing = false);
    }
  }

  Future<void> _pickGallery() async {
    if (_working) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickMultiImage(
        imageQuality: 95,
        maxWidth: DocumentScannerService.maxCapturedDimension.toDouble(),
        limit: 30,
      );
      if (picked.isEmpty) return;
      if (!mounted) {
        final cacheRoot = await _resolveCacheRoot();
        for (final x in picked) {
          await _deletePickedSource(x, cacheRoot: cacheRoot, fromCamera: false);
        }
        return;
      }
      await _addPicked(picked, fromCamera: false);
    } catch (e) {
      SafeLog.warn('Scanner gallery failed: ${e.runtimeType}', name: 'scan');
      _say(
        'Не удалось открыть галерею. Проверьте разрешение на доступ к фото.',
        error: true,
      );
    }
  }

  Future<void> _pickFiles() async {
    if (_working) return;
    PickedFiles? picked;
    try {
      picked = await pickFilesInteractive(
        dialogTitle: 'Выберите изображения страниц',
      );
      if (picked.files.isEmpty || !mounted) return;
      final images = <XFile>[];
      final skipped = <String>[];
      for (final f in picked.files) {
        final name = p.basename(f.path);
        if (DocumentScannerService.isSupportedImageFilename(name)) {
          images.add(XFile(f.path));
        } else {
          skipped.add(name);
        }
      }
      if (images.isEmpty) {
        if (mounted) {
          _say(
            skipped.isEmpty
                ? 'Файлы не выбраны.'
                : 'Файлы не являются поддерживаемыми изображениями: ${skipped.take(3).join(', ')}${skipped.length > 3 ? ' и ещё ${skipped.length - 3}' : ''}. PDF добавляйте через вкладку «Файлы» документа.',
            error: true,
          );
        }
        return;
      }
      await _addPicked(images, fromCamera: false);
      if (skipped.isNotEmpty && mounted) {
        setState(() {
          _message =
              '${_message ?? ''} Не изображения пропущены: ${skipped.take(3).join(', ')}${skipped.length > 3 ? ' и ещё ${skipped.length - 3}' : ''}.'
                  .trim();
        });
      }
    } catch (e) {
      SafeLog.warn('Scanner file pick failed: ${e.runtimeType}', name: 'scan');
      _say('Не удалось открыть файлы.', error: true);
    } finally {
      await picked?.disposeTemporary();
    }
  }

  Future<void> _pasteFromClipboard() async {
    if (_working) return;
    try {
      final bytes = await Pasteboard.image;
      if (bytes == null || bytes.isEmpty) {
        _say(
          'В буфере обмена нет изображения. Скопируйте скриншот или картинку и повторите.',
          error: true,
        );
        return;
      }
      await _addRawImages([bytes]);
    } catch (e) {
      SafeLog.warn(
        'Scanner clipboard paste failed: ${e.runtimeType}',
        name: 'scan',
      );
      _say('Не удалось вставить изображение из буфера обмена.', error: true);
    }
  }

  Future<void> _setFilter(ScanFilterMode mode) async {
    if (_working || mode == _filter) return;
    if (_pages.isEmpty) {
      setState(() => _filter = mode);
      return;
    }
    final oldFilter = _filter;
    setState(() => _filter = mode);
    await _reprocessAll(
      resetCrops: false,
      doneMessage: 'Фильтр «${mode.labelRu}» применён',
      restoreGlobals: () => _filter = oldFilter,
    );
  }

  Future<void> _setAutoCrop(bool value) async {
    if (_working || value == _autoCrop) return;
    final old = _autoCrop;
    setState(() => _autoCrop = value);
    if (_pages.isNotEmpty) {
      await _reprocessAll(
        resetCrops: true,
        doneMessage: 'Автообрезка полей применена',
        restoreGlobals: () => _autoCrop = old,
      );
    }
  }

  Future<void> _setAutoStraighten(bool value) async {
    if (_working || value == _autoStraighten) return;
    final old = _autoStraighten;
    setState(() => _autoStraighten = value);
    if (_pages.isNotEmpty) {
      await _reprocessAll(
        resetCrops: true,
        doneMessage: 'Выравнивание перекоса применено',
        restoreGlobals: () => _autoStraighten = old,
      );
    }
  }

  Future<void> _reprocessAllCurrent() async {
    if (_working || _pages.isEmpty) return;
    await _reprocessAll(
      resetCrops: false,
      doneMessage: 'Страницы пересобраны из оригиналов',
    );
  }

  Future<void> _reprocessAll({
    required bool resetCrops,
    required String doneMessage,
    VoidCallback? restoreGlobals,
  }) async {
    if (_working || _pages.isEmpty) return;
    final snapshot = List<_ScanPage>.of(_pages);
    final filter = _filter;
    final autoCrop = _autoCrop;
    final autoStraighten = _autoStraighten;
    setState(() {
      _busy = true;
      _batch = true;
      _cancelRequested = false;
      _progressDone = 0;
      _progressTotal = snapshot.length;
      _progressLabel = 'Обработка страниц';
      _undoPage = null;
      _undoIndex = null;
      _message = null;
      _error = false;
    });
    var done = 0;
    var cancelled = false;
    final previous =
        <
          ({_ScanPage page, ScanPageOptions options, ScanPageResult rendered})
        >[];
    try {
      for (var i = 0; i < snapshot.length; i++) {
        if (_cancelRequested) {
          cancelled = true;
          break;
        }
        final page = snapshot[i];
        if (mounted) {
          setState(
            () => _progressLabel = 'Страница ${i + 1} из ${snapshot.length}',
          );
        }
        final options = page.options.copyWith(
          filter: filter,
          autoCrop: autoCrop,
          autoStraighten: autoStraighten,
          clearCrop: resetCrops,
        );
        try {
          final rendered = await _scanner.renderPage(
            page.original.bytes,
            options: options,
          );
          if (!mounted) return;
          if (rendered.isValid) {
            setState(() {
              previous.add((
                page: page,
                options: page.options,
                rendered: page.rendered,
              ));
              page.options = options;
              page.rendered = rendered;
              done++;
            });
          }
        } catch (e) {
          SafeLog.warn(
            'Scanner reprocess failed: ${e.runtimeType}',
            name: 'scan',
          );
        }
        if (mounted) setState(() => _progressDone = i + 1);
      }
      if (mounted) {
        setState(() {
          if (cancelled) {
            for (final entry in previous) {
              entry.page.options = entry.options;
              entry.page.rendered = entry.rendered;
            }
            restoreGlobals?.call();
            _message = 'Обработка отменена: изменения не применены.';
            _error = false;
          } else {
            _message = '$doneMessage: $done из ${snapshot.length}.';
            _error = done == 0;
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _batch = false;
          _progressDone = 0;
          _progressTotal = 0;
        });
      }
    }
  }

  Future<void> _rotate(int index, {bool clockwise = true}) async {
    if (_working || index < 0 || index >= _pages.length) return;
    final page = _pages[index];
    final turns = (page.options.quarterTurns + (clockwise ? 1 : 3)) % 4;
    final oldCrop = page.options.crop;
    final oldQuad = page.options.perspective;
    final options = page.options.copyWith(
      quarterTurns: turns,
      crop: oldCrop == null
          ? null
          : (clockwise ? oldCrop.rotatedCw() : oldCrop.rotatedCcw()),
      perspective: oldQuad == null
          ? null
          : (clockwise ? oldQuad.rotatedCw() : oldQuad.rotatedCcw()),
    );
    setState(() {
      _busy = true;
      _progressLabel = 'Поворот страницы';
    });
    try {
      final rotated = await _scanner.renderPage(
        page.original.bytes,
        options: options,
      );
      if (!mounted) return;
      if (rotated.isValid) {
        setState(() {
          page.options = options;
          page.rendered = rotated;
          _undoPage = null;
          _undoIndex = null;
        });
        _say(
          oldCrop != null || oldQuad != null
              ? 'Страница повёрнута; кадрирование и перспектива сохранены.'
              : 'Страница повёрнута.',
        );
      }
    } catch (e) {
      SafeLog.warn('Scanner rotate failed: ${e.runtimeType}', name: 'scan');
      _say('Не удалось повернуть страницу.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openCrop(int index) async {
    if (_working || index < 0 || index >= _pages.length) return;
    final page = _pages[index];
    final fullOptions = page.options.copyWith(
      filter: _filter,
      autoCrop: _autoCrop,
      autoStraighten: _autoStraighten,
      clearCrop: true,
    );
    setState(() {
      _busy = true;
      _progressLabel = 'Подготовка кадрирования';
    });
    ScanPageResult full;
    try {
      full = await _scanner.renderPage(
        page.original.bytes,
        options: fullOptions,
      );
    } catch (e) {
      SafeLog.warn(
        'Scanner crop prepare failed: ${e.runtimeType}',
        name: 'scan',
      );
      if (mounted) {
        setState(() => _busy = false);
        _say('Не удалось подготовить страницу к кадрированию.', error: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final crop = await showDialog<ScanCrop>(
      context: context,
      builder: (_) => _CropPageDialog(
        imageBytes: full.bytes,
        imageWidth: full.width,
        imageHeight: full.height,
        initialCrop: page.options.crop,
      ),
    );
    if (!mounted || crop == null || !_pages.contains(page)) return;
    final newOptions = page.options.copyWith(
      filter: _filter,
      autoCrop: _autoCrop,
      autoStraighten: _autoStraighten,
      crop: crop.isFull ? null : crop,
      clearCrop: crop.isFull,
    );
    if (crop.isFull) {
      setState(() {
        page.options = newOptions;
        page.rendered = full;
        _undoPage = null;
        _undoIndex = null;
      });
      _say('Кадрирование сброшено.');
      return;
    }
    setState(() {
      _busy = true;
      _progressLabel = 'Применение кадрирования';
    });
    try {
      final rendered = await _scanner.renderPage(
        page.original.bytes,
        options: newOptions,
      );
      if (!mounted) return;
      if (rendered.isValid) {
        setState(() {
          page.options = newOptions;
          page.rendered = rendered;
          _undoPage = null;
          _undoIndex = null;
        });
        _say('Кадрирование применено.');
      }
    } catch (e) {
      SafeLog.warn('Scanner crop apply failed: ${e.runtimeType}', name: 'scan');
      _say('Не удалось применить кадрирование.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPerspective(int index) async {
    if (_working || index < 0 || index >= _pages.length) return;
    final page = _pages[index];
    final baseOptions = page.options.copyWith(
      filter: ScanFilterMode.original,
      autoCrop: false,
      autoStraighten: false,
      clearCrop: true,
      clearPerspective: true,
    );
    setState(() {
      _busy = true;
      _progressLabel = 'Подготовка выравнивания перспективы';
    });
    ScanPageResult base;
    try {
      base = await _scanner.renderPage(
        page.original.bytes,
        options: baseOptions,
      );
    } catch (e) {
      SafeLog.warn(
        'Scanner perspective prepare failed: ${e.runtimeType}',
        name: 'scan',
      );
      if (mounted) {
        setState(() => _busy = false);
        _say('Не удалось подготовить страницу к выравниванию.', error: true);
      }
      return;
    }
    ScanQuad? detected;
    try {
      detected = await _scanner.detectPerspective(base.bytes);
    } catch (_) {
      detected = null;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final quad = await showDialog<ScanQuad>(
      context: context,
      builder: (_) => _PerspectivePageDialog(
        imageBytes: base.bytes,
        imageWidth: base.width,
        imageHeight: base.height,
        initialQuad: page.options.perspective,
        detectedQuad: detected,
      ),
    );
    if (!mounted || quad == null || !_pages.contains(page)) return;
    if (quad.isFull && page.options.perspective == null) {
      _say('Перспектива не выбрана.');
      return;
    }
    if (!quad.isFull && !quad.isValid) {
      _say('Некорректные углы перспективы.', error: true);
      return;
    }
    final clear = quad.isFull;
    final newOptions = clear
        ? page.options.copyWith(clearPerspective: true, clearCrop: true)
        : page.options.copyWith(perspective: quad, clearCrop: true);
    setState(() {
      _busy = true;
      _progressLabel = 'Применение перспективы';
    });
    try {
      final rendered = await _scanner.renderPage(
        page.original.bytes,
        options: newOptions,
      );
      if (!mounted) return;
      if (rendered.isValid) {
        setState(() {
          page.options = newOptions;
          page.rendered = rendered;
          _undoPage = null;
          _undoIndex = null;
        });
        _say(clear ? 'Перспектива сброшена.' : 'Перспектива выровнена.');
      }
    } catch (e) {
      SafeLog.warn(
        'Scanner perspective apply failed: ${e.runtimeType}',
        name: 'scan',
      );
      _say('Не удалось применить перспективу.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _move(int index, int delta) {
    if (_working) return;
    final target = index + delta;
    if (target < 0 || target >= _pages.length) return;
    setState(() {
      final page = _pages.removeAt(index);
      _pages.insert(target, page);
      _undoPage = null;
      _undoIndex = null;
    });
  }

  void _remove(int index) {
    if (_working || index < 0 || index >= _pages.length) return;
    final page = _pages[index];
    setState(() {
      _pages.removeAt(index);
      _undoPage = page;
      _undoIndex = index;
      _saved = false;
      _message = _pages.isEmpty
          ? 'Страница удалена. Список страниц пуст.'
          : 'Страница удалена. Осталось: ${_pages.length}.';
      _error = false;
    });
  }

  void _undoRemove() {
    final page = _undoPage;
    if (_working || page == null) return;
    final index = (_undoIndex ?? _pages.length).clamp(0, _pages.length);
    setState(() {
      _pages.insert(index, page);
      _undoPage = null;
      _undoIndex = null;
      _saved = false;
      _message = 'Страница восстановлена. Всего: ${_pages.length}.';
      _error = false;
    });
  }

  Future<void> _clear() async {
    if (_working || _pages.isEmpty) return;
    final ok = await confirmAction(
      context,
      title: 'Очистить страницы?',
      message:
          'Будут удалены все несохранённые страницы (${_pages.length}). Это действие нельзя отменить.',
      confirmLabel: 'Очистить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _pages.clear();
      _undoPage = null;
      _undoIndex = null;
      _saved = false;
      _message = 'Страницы очищены.';
      _error = false;
    });
  }

  void _openPreview(int index) {
    if (index < 0 || index >= _pages.length) return;
    final page = _pages[index];
    showDialog<void>(
      context: context,
      builder: (_) => _PagePreviewDialog(
        page: page.rendered,
        index: index,
        total: _pages.length,
        filterLabel: page.options.filter.labelRu,
      ),
    );
  }

  Future<void> _importFromPdf() async {
    if (_working) return;
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        dialogTitle: 'Выберите PDF для правки страниц',
      );
      if (picked.isEmpty || !mounted) return;
      final pf = picked.first;
      final bytes = pf.path != null && File(pf.path!).existsSync()
          ? await File(pf.path!).readAsBytes()
          : await pf.readAsBytes();
      setState(() {
        _busy = true;
        _progressLabel = 'Импорт страниц PDF…';
        _progressDone = 0;
        _progressTotal = 1;
        _message = null;
      });
      final pages = await PdfRenderService.rasterizePdfBytes(
        bytes,
        dpi: 150,
        jpegQuality: 88,
        maxPages: 30,
        onPage: (done, total) {
          if (!mounted) return;
          setState(() {
            _progressDone = done;
            _progressTotal = total;
            _progressLabel = 'Импорт страницы PDF $done из $total…';
          });
        },
      );
      if (pages.isEmpty) {
        _say('В выбранном PDF нет страниц.', error: true);
        return;
      }
      var added = 0;
      final baseOpts = _currentOptions().copyWith(
        filter: ScanFilterMode.original,
        autoCrop: false,
        autoStraighten: false,
      );
      for (final rendered in pages) {
        if (!mounted) break;
        final prep = await _scanner.preparePage(
          rendered.imageBytes,
          options: baseOpts,
        );
        if (!mounted) break;
        setState(() {
          _pages.add(
            _ScanPage(
              id: _nextId++,
              original: prep.original,
              options: baseOpts,
              rendered: prep.rendered,
            ),
          );
          _saved = false;
        });
        added++;
      }
      if (added > 0 && mounted) {
        _say('Добавлено страниц из PDF: $added.');
      }
    } catch (e) {
      if (mounted) _say('Не удалось импортировать PDF: $e', error: true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressLabel = '';
        });
      }
    }
  }

  Future<void> _splitSpread(int index) async {
    if (_working || index < 0 || index >= _pages.length) return;
    final page = _pages[index];
    setState(() {
      _busy = true;
      _progressLabel = 'Разделение разворота…';
    });
    try {
      final (left, right) = await _scanner.splitSpreadPage(
        page.rendered.bytes,
        options: page.options,
      );
      if (!mounted) return;
      setState(() {
        final leftPage = _ScanPage(
          id: _nextId++,
          original: left,
          options: page.options.copyWith(clearCrop: true, clearPerspective: true),
          rendered: left,
        );
        final rightPage = _ScanPage(
          id: _nextId++,
          original: right,
          options: page.options.copyWith(clearCrop: true, clearPerspective: true),
          rendered: right,
        );
        _pages.removeAt(index);
        _pages.insertAll(index, [leftPage, rightPage]);
        _saved = false;
      });
      _say('Разворот разделён на 2 страницы.');
    } catch (e) {
      if (mounted) _say('Не удалось разделить разворот: $e', error: true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressLabel = '';
        });
      }
    }
  }

  int _estimatedPdfBytes() {
    if (_pages.isEmpty) return 0;
    final rawSum = _pages.fold<int>(
      0,
      (acc, p) => acc + p.rendered.bytes.length,
    );
    final factor = switch (_pdfPreset) {
      ScanPdfPreset.compact => 0.42,
      ScanPdfPreset.standard => 0.72,
      ScanPdfPreset.archive => 1.0,
    };
    return (rawSum * factor).round();
  }

  Future<void> _save() async {
    if (_working || _pages.isEmpty) return;
    final controller = AppScope.read(context);
    final docId = widget.attachToDocId;
    final rawTitle = _titleController.text.trim();
    final title = rawTitle.isEmpty ? _defaultTitle() : rawTitle;
    final stem = _safeFileStem(title);
    final fileName = '$stem.pdf';
    Directory? tmpDir;
    File? tmp;
    setState(() {
      _saving = true;
      _message = null;
      _error = false;
    });
    try {
      final pdf = await _scanner.buildPdf(
        [for (final page in _pages) page.rendered.bytes],
        title: stem,
        preset: _pdfPreset,
      );
      final baseTmp = Directory(p.join(controller.vaultDir.path, 'tmp'));
      if (!baseTmp.existsSync()) baseTmp.createSync(recursive: true);
      tmpDir = Directory(
        p.join(baseTmp.path, 'scan_${DateTime.now().microsecondsSinceEpoch}'),
      );
      tmpDir.createSync(recursive: true);
      tmp = File(p.join(tmpDir.path, fileName));
      await tmp.writeAsBytes(pdf, flush: true);
      if (!mounted) return;
      if (docId != null && docId.isNotEmpty) {
        final results = await controller.addAttachmentsToDocument(docId, [tmp]);
        if (!mounted) return;
        final first = results.isEmpty ? null : results.first;
        if (first == null ||
            first.status == 'failed' ||
            first.status == 'cancelled') {
          _say(
            first?.message ?? 'Не удалось прикрепить скан к документу.',
            error: true,
          );
          return;
        }
        if (first.status == 'duplicate') {
          _say(
            '${first.message} Страницы оставлены в сканере — измените название или прикрепите PDF к другому документу.',
            error: true,
          );
          return;
        }
        setState(() {
          _pages.clear();
          _undoPage = null;
          _undoIndex = null;
          _saved = true;
          _titleController.text = _defaultTitle();
        });
        final updated = controller.viewById(docId);
        final attId =
            updated?.attachments
                .where((a) => a.originalFilename == fileName)
                .lastOrNull
                ?.id ??
            updated?.attachments.lastOrNull?.id;
        final route =
            '/doc/$docId?tab=files${attId != null ? '&att=$attId' : ''}';
        showSnack(
          context,
          first.ocrStatus == 'pending'
              ? 'Скан сохранён в документ. OCR ожидает очереди распознавания.'
              : 'Скан сохранён в документ, OCR запущен.',
        );
        context.go(route);
      } else {
        final toInbox = _toInbox;
        final results = await controller.importFiles([tmp], toInbox: toInbox);
        if (!mounted) return;
        final first = results.isEmpty ? null : results.first;
        if (first == null ||
            first.status == 'failed' ||
            first.status == 'cancelled') {
          _say(first?.message ?? 'Не удалось импортировать скан.', error: true);
          return;
        }
        if (first.status == 'duplicate') {
          _say(
            '${first.message} Страницы оставлены в сканере — измените название PDF, чтобы сохранить скан как новый файл.',
            error: true,
          );
          return;
        }
        setState(() {
          _pages.clear();
          _undoPage = null;
          _undoIndex = null;
          _saved = true;
          _titleController.text = _defaultTitle();
        });
        showSnack(
          context,
          first.message.isNotEmpty
              ? first.message
              : (toInbox
                    ? 'Скан сохранён во «Входящие» и отправлен на OCR.'
                    : 'Скан сохранён в реестр и отправлен на OCR.'),
        );
        final newDocId = first.documentId;
        if (_autoAssignAsn && newDocId != null && newDocId.isNotEmpty) {
          await controller.assignDocumentAsn(newDocId);
        }
        if (!mounted) return;
        context.go(
          newDocId != null
              ? '/doc/$newDocId?tab=files'
              : (toInbox ? '/inbox' : '/registry'),
        );
      }
    } catch (e) {
      SafeLog.warn('Scanner save failed: ${e.runtimeType}', name: 'scan');
      _say(
        e is FormatException
            ? 'Не удалось собрать PDF: ${e.message}'
            : 'Не удалось собрать PDF: проверьте страницы и повторите.',
        error: true,
      );
    } finally {
      if (tmpDir != null) {
        try {
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        } catch (_) {}
      }
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _confirmLeave() async {
    if (_working) return false;
    if (_pages.isEmpty || _saved) return true;
    return confirmAction(
      context,
      title: 'Покинуть сканер?',
      message:
          'Несохранённые страницы (${_pages.length}) будут потеряны. Сохраните PDF или вернитесь к сканированию.',
      confirmLabel: 'Выйти без сохранения',
      destructive: true,
    );
  }

  Widget _buildProgressBanner(ThemeData theme) {
    if (!_working) return const SizedBox.shrink();
    final label = _saving
        ? 'Сборка и сохранение PDF…'
        : _capturing
        ? 'Открытие камеры…'
        : (_progressLabel.isEmpty ? 'Обработка…' : _progressLabel);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SectionCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: _batch && _progressTotal > 0
                    ? _progressDone / _progressTotal
                    : null,
                minHeight: 5,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _batch && _progressTotal > 0
                        ? '$label · $_progressDone из $_progressTotal'
                        : label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (_batch) ...[
                  const SizedBox(width: 8),
                  TextButton.icon(
                    onPressed: _cancelRequested
                        ? null
                        : () => setState(() => _cancelRequested = true),
                    icon: const Icon(Icons.cancel_outlined, size: 16),
                    label: Text(_cancelRequested ? 'Отмена…' : 'Отменить'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final attach = widget.attachToDocId;
    final autoOcr = AppScope.read(context).settings.ocrAutoOnImport;
    final actions = <Widget>[
      if (_cameraSupported)
        FilledButton.icon(
          onPressed: _working ? null : _capture,
          icon: _capturing
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.camera_alt_rounded, size: 18),
          label: Text(
            _pages.isEmpty ? 'Снять страницу' : 'Снять ещё (${_pages.length})',
          ),
        ),
      if (_cameraSupported)
        OutlinedButton.icon(
          onPressed: _working ? null : _pickGallery,
          icon: const Icon(Icons.photo_library_outlined, size: 18),
          label: const Text('Галерея'),
        )
      else
        FilledButton.icon(
          onPressed: _working ? null : _pickGallery,
          icon: const Icon(Icons.photo_library_outlined, size: 18),
          label: const Text('Галерея'),
        ),
      OutlinedButton.icon(
        onPressed: _working ? null : _pickFiles,
        icon: const Icon(Icons.folder_open_outlined, size: 18),
        label: const Text('Файлы'),
      ),
      OutlinedButton.icon(
        key: const ValueKey('scanner-import-pdf-btn'),
        onPressed: _working ? null : _importFromPdf,
        icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
        label: const Text('Из PDF'),
      ),
      OutlinedButton.icon(
        key: const ValueKey('scanner-qr-sep-btn'),
        onPressed: _working
            ? null
            : () async {
                final c = AppScope.read(context);
                final pdfBytes = await c.buildAsnSeparatorPdf(count: 2);
                final ok = await saveBytesInteractive(
                  fileName: 'docradar_qr_separators.pdf',
                  bytes: pdfBytes,
                  mimeType: 'application/pdf',
                  dialogTitle: 'Сохранить QR-разделители (PDF)',
                );
                if (ok && mounted) {
                  _say('Листы-разделители QR (PDF) сохранены.');
                }
              },
        icon: const Icon(Icons.qr_code_2_rounded, size: 18),
        label: const Text('QR-разделители'),
      ),
      FilterChip(
        selected: _autoAssignAsn,
        onSelected: _working
            ? null
            : (v) => setState(() => _autoAssignAsn = v),
        avatar: const Icon(Icons.tag_rounded, size: 16),
        label: const Text('Присвоить ASN'),
      ),
      if (_cameraSupported)
        FilterChip(
          selected: _batchCapture,
          onSelected: _working
              ? null
              : (v) => setState(() => _batchCapture = v),
          avatar: const Icon(Icons.burst_mode_outlined, size: 16),
          label: const Text('Серийная съёмка'),
        ),
      if (_isDesktop)
        OutlinedButton.icon(
          onPressed: _working ? null : _pasteFromClipboard,
          icon: const Icon(Icons.content_paste_rounded, size: 18),
          label: const Text('Из буфера'),
        ),
    ];
    return PopScope(
      canPop: _pages.isEmpty || _saved,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final ok = await _confirmLeave();
        if (!ok || !mounted) return;
        setState(() {
          _pages.clear();
          _saved = true;
        });
        if (context.canPop()) {
          context.pop();
        } else if (attach != null && attach.isNotEmpty) {
          context.go('/doc/$attach?tab=files');
        } else {
          context.go('/inbox');
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          final pad = wide ? 28.0 : 16.0;
          return ListView(
            padding: EdgeInsets.fromLTRB(pad, pad, pad, 120),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PageHeader(
                        title: 'Сканер документов',
                        subtitle: attach == null
                            ? 'Многостраничный захват: камера, галерея, файлы или буфер → фильтр и кадрирование → один PDF с автоматическим OCR'
                            : 'Сканирование в документ: страницы будут собраны в один PDF и прикреплены к текущей карточке',
                        actions: actions,
                      ),
                      const SizedBox(height: 12),
                      if (_message != null) ...[
                        _Banner(text: _message!, error: _error),
                        const SizedBox(height: 12),
                      ],
                      _buildProgressBanner(theme),
                      SectionCard(
                        title: 'Параметры сканирования',
                        subtitle: 'Фильтр и геометрия пересобирают страницы из сохранённых оригиналов — исходный снимок не портится',
                        icon: Icons.tune_rounded,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Фильтр обработки',
                              style: theme.textTheme.labelLarge,
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final mode in ScanFilterMode.values)
                                  ChoiceChip(
                                    key: ValueKey('scan-filter-${mode.name}'),
                                    avatar: Icon(_filterIcon(mode), size: 16),
                                    label: Text(mode.shortLabelRu),
                                    selected: _filter == mode,
                                    onSelected: _working
                                        ? null
                                        : (_) => unawaited(_setFilter(mode)),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _filter.descriptionRu,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilterChip(
                                  key: const ValueKey('scan-autocrop'),
                                  selected: _autoCrop,
                                  onSelected: _working
                                      ? null
                                      : (v) => unawaited(_setAutoCrop(v)),
                                  avatar: const Icon(
                                    Icons.crop_free_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Автообрезка полей'),
                                ),
                                FilterChip(
                                  key: const ValueKey('scan-autostraighten'),
                                  selected: _autoStraighten,
                                  onSelected: _working
                                      ? null
                                      : (v) => unawaited(_setAutoStraighten(v)),
                                  avatar: const Icon(
                                    Icons.straighten_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Выравнивание перекоса'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _working || _pages.isEmpty
                                      ? null
                                      : _reprocessAllCurrent,
                                  icon: const Icon(
                                    Icons.auto_fix_high_rounded,
                                    size: 17,
                                  ),
                                  label: const Text(
                                    'Пересобрать из оригиналов',
                                  ),
                                ),
                                if (_undoPage != null)
                                  TextButton.icon(
                                    onPressed: _working ? null : _undoRemove,
                                    icon: const Icon(
                                      Icons.undo_rounded,
                                      size: 17,
                                    ),
                                    label: const Text('Вернуть страницу'),
                                  ),
                                if (_pages.isNotEmpty)
                                  TextButton.icon(
                                    onPressed: _working ? null : _clear,
                                    icon: const Icon(
                                      Icons.clear_all_rounded,
                                      size: 17,
                                    ),
                                    label: const Text('Очистить'),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _pages.isEmpty
                                  ? 'Добавьте первую страницу: снимите камерой или выберите готовые изображения.'
                                  : 'Страниц: ${_pages.length}. Нажмите на миниатюру для полноэкранного просмотра; порядок, поворот и кадрирование — в карточках.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (_pages.isEmpty)
                        const SectionCard(
                          title: 'Страницы скана',
                          icon: Icons.pages_outlined,
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: EmptyState(
                              icon: Icons.document_scanner_outlined,
                              title: 'Пока нет страниц',
                              message: 'Снимите страницу камерой или добавьте фото/сканы из галереи, файлов либо буфера обмена. Каждая страница обрабатывается в фоновом изоляте; после сохранения всё остаётся зашифрованным.',
                            ),
                          ),
                        )
                      else
                        SectionCard(
                          title: 'Страницы скана (${_pages.length})',
                          subtitle: 'Миниатюры строятся из уменьшенных копий; полноразмерные страницы нужны только для просмотра и сохранения',
                          icon: Icons.pages_outlined,
                          child: LayoutBuilder(
                            builder: (context, gridConstraints) {
                              final width = gridConstraints.maxWidth;
                              final cols = width < 300
                                  ? 1
                                  : (width < 560 ? 2 : (width < 860 ? 3 : 4));
                              final ratio = cols == 1
                                  ? 1.12
                                  : (cols == 2
                                        ? 0.72
                                        : (cols == 3 ? 0.8 : 0.88));
                              return GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: cols,
                                      mainAxisSpacing: 10,
                                      crossAxisSpacing: 10,
                                      childAspectRatio: ratio,
                                    ),
                                itemCount: _pages.length,
                                itemBuilder: (context, i) {
                                  final page = _pages[i];
                                  return _ScanPageCard(
                                    page: page,
                                    index: i,
                                    total: _pages.length,
                                    busy: _working,
                                    onPreview: () => _openPreview(i),
                                    onRotateRight: () => unawaited(_rotate(i)),
                                    onAction: (action) {
                                      switch (action) {
                                        case _PageAction.rotateLeft:
                                          unawaited(
                                            _rotate(i, clockwise: false),
                                          );
                                        case _PageAction.moveLeft:
                                          _move(i, -1);
                                        case _PageAction.moveRight:
                                          _move(i, 1);
                                        case _PageAction.crop:
                                          unawaited(_openCrop(i));
                                        case _PageAction.perspective:
                                          unawaited(_openPerspective(i));
                                        case _PageAction.splitSpread:
                                          unawaited(_splitSpread(i));
                                        case _PageAction.delete:
                                          _remove(i);
                                      }
                                    },
                                  );
                                },
                              );
                            },
                          ),
                        ),
                      const SizedBox(height: 14),
                      SectionCard(
                        title: 'Сохранение PDF',
                        icon: Icons.picture_as_pdf_outlined,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _titleController,
                              enabled: !_working,
                              maxLength: 80,
                              decoration: const InputDecoration(
                                labelText: 'Название PDF',
                                helperText: 'Используется как имя файла и заголовок документа',
                                counterText: '',
                              ),
                            ),
                            if (attach == null) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ChoiceChip(
                                    key: const ValueKey('scan-dest-inbox'),
                                    label: const Text('Во «Входящие»'),
                                    avatar: const Icon(
                                      Icons.inbox_outlined,
                                      size: 16,
                                    ),
                                    selected: _toInbox,
                                    onSelected: _working
                                        ? null
                                        : (_) =>
                                              setState(() => _toInbox = true),
                                  ),
                                  ChoiceChip(
                                    key: const ValueKey('scan-dest-registry'),
                                    label: const Text('Сразу в реестр'),
                                    avatar: const Icon(
                                      Icons.inventory_2_outlined,
                                      size: 16,
                                    ),
                                    selected: !_toInbox,
                                    onSelected: _working
                                        ? null
                                        : (_) =>
                                              setState(() => _toInbox = false),
                                  ),
                                ],
                              ),
                            ],
                            if (_pages.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  for (final pr in ScanPdfPreset.values)
                                    ChoiceChip(
                                      key: ValueKey('scan-pdf-${pr.name}'),
                                      label: Text(pr.labelRu),
                                      selected: _pdfPreset == pr,
                                      onSelected: _working
                                          ? null
                                          : (_) => setState(
                                              () => _pdfPreset = pr,
                                            ),
                                    ),
                                  Text(
                                    '~${(_estimatedPdfBytes() / 1024).round()} КБ',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: _working || _pages.isEmpty
                                  ? null
                                  : _save,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                              ),
                              icon: _saving
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.picture_as_pdf_rounded),
                              label: Text(
                                _pages.isEmpty
                                    ? 'Добавьте страницы для сохранения PDF'
                                    : attach != null
                                    ? 'Прикрепить PDF к документу (${_pages.length} ${pluralRu(_pages.length, 'страница', 'страницы', 'страниц')})'
                                    : 'Сохранить PDF (${_pages.length} ${pluralRu(_pages.length, 'страница', 'страницы', 'страниц')})',
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              !autoOcr
                                  ? 'Скан будет сохранён. OCR отложен — запустите очередь распознавания из настроек или карточки вложения.'
                                  : (attach == null
                                        ? (_toInbox
                                              ? 'Скан попадёт во «Входящие»; текст будет распознан офлайн и подставлен в пустые поля.'
                                              : 'Скан будет создан сразу как документ реестра; OCR запустится автоматически.')
                                        : 'PDF будет добавлен во вложения документа и сразу отправлен на OCR.'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static IconData _filterIcon(ScanFilterMode mode) => switch (mode) {
    ScanFilterMode.bw => Icons.contrast_rounded,
    ScanFilterMode.stamps => Icons.approval_outlined,
    ScanFilterMode.gray => Icons.gradient_rounded,
    ScanFilterMode.color => Icons.palette_outlined,
    ScanFilterMode.original => Icons.image_outlined,
  };
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.error});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color:
            (error
                    ? theme.colorScheme.errorContainer
                    : theme.colorScheme.primaryContainer)
                .withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              error ? Icons.error_outline_rounded : Icons.info_outline_rounded,
              size: 19,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanPageCard extends StatelessWidget {
  const _ScanPageCard({
    required this.page,
    required this.index,
    required this.total,
    required this.busy,
    required this.onPreview,
    required this.onRotateRight,
    required this.onAction,
  });

  final _ScanPage page;
  final int index;
  final int total;
  final bool busy;
  final VoidCallback onPreview;
  final VoidCallback onRotateRight;
  final ValueChanged<_PageAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = page.rendered.previewBytes ?? page.rendered.bytes;
    return Semantics(
      label: 'Страница ${index + 1} из $total',
      container: true,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Expanded(
              child: Tooltip(
                message: 'Открыть страницу',
                child: Material(
                  color: Colors.white,
                  child: InkWell(
                    onTap: busy ? null : onPreview,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Center(
                        child: Image.memory(
                          preview,
                          key: ValueKey('scan-page-image-$index'),
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.low,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 2, 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${index + 1}/$total',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Повернуть вправо',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    onPressed: busy ? null : onRotateRight,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(40, 40),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.rotate_right_rounded, size: 19),
                  ),
                  PopupMenuButton<_PageAction>(
                    tooltip: 'Действия со страницей',
                    padding: EdgeInsets.zero,
                    iconSize: 19,
                    icon: const Icon(Icons.more_vert_rounded),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(40, 40),
                      maximumSize: const Size(40, 40),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    onSelected: busy ? null : onAction,
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: _PageAction.rotateLeft,
                        enabled: !busy,
                        child: const _MenuRow(
                          icon: Icons.rotate_left_rounded,
                          label: 'Повернуть влево',
                        ),
                      ),
                      PopupMenuItem(
                        value: _PageAction.moveLeft,
                        enabled: !busy && index > 0,
                        child: const _MenuRow(
                          icon: Icons.arrow_back_rounded,
                          label: 'Переместить левее',
                        ),
                      ),
                      PopupMenuItem(
                        value: _PageAction.moveRight,
                        enabled: !busy && index < total - 1,
                        child: const _MenuRow(
                          icon: Icons.arrow_forward_rounded,
                          label: 'Переместить правее',
                        ),
                      ),
                      PopupMenuItem(
                        value: _PageAction.crop,
                        enabled: !busy,
                        child: const _MenuRow(
                          icon: Icons.crop_rounded,
                          label: 'Кадрировать',
                        ),
                      ),
                      PopupMenuItem(
                        value: _PageAction.perspective,
                        enabled: !busy,
                        child: const _MenuRow(
                          icon: Icons.crop_free_rounded,
                          label: 'Выровнять перспективу',
                        ),
                      ),
                      PopupMenuItem(
                        value: _PageAction.splitSpread,
                        enabled: !busy,
                        child: const _MenuRow(
                          icon: Icons.chrome_reader_mode_outlined,
                          label: 'Разделить разворот (2 стр.)',
                        ),
                      ),
                      PopupMenuItem(
                        value: _PageAction.delete,
                        enabled: !busy,
                        child: const _MenuRow(
                          icon: Icons.delete_outline_rounded,
                          label: 'Удалить страницу',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 18),
      const SizedBox(width: 8),
      Expanded(
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ],
  );
}

class _PagePreviewDialog extends StatelessWidget {
  const _PagePreviewDialog({
    required this.page,
    required this.index,
    required this.total,
    required this.filterLabel,
  });

  final ScanPageResult page;
  final int index;
  final int total;
  final String filterLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final media = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 900,
          maxHeight: media.height * 0.88,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Страница ${index + 1} из $total',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть просмотр',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                '$filterLabel · ${page.width}×${page.height} px',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    color: theme.colorScheme.surfaceContainerLow,
                    child: InteractiveViewer(
                      minScale: 0.5,
                      maxScale: 7,
                      boundaryMargin: const EdgeInsets.all(80),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Image.memory(
                            page.bytes,
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Text(
                'Масштабирование: сведите/разведите пальцы или используйте колесо мыши.',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropPageDialog extends StatefulWidget {
  const _CropPageDialog({
    required this.imageBytes,
    required this.imageWidth,
    required this.imageHeight,
    this.initialCrop,
  });

  final Uint8List imageBytes;
  final int imageWidth;
  final int imageHeight;
  final ScanCrop? initialCrop;

  @override
  State<_CropPageDialog> createState() => _CropPageDialogState();
}

class _CropPageDialogState extends State<_CropPageDialog> {
  static const double _minSize = 0.06;
  static const double _hitRadius = 0.16;
  late Rect _crop;
  int? _dragCorner;
  Size _boxSize = Size.zero;

  @override
  void initState() {
    super.initState();
    final c = widget.initialCrop;
    _crop = c == null || c.isFull
        ? const Rect.fromLTWH(0, 0, 1, 1)
        : Rect.fromLTWH(c.left, c.top, c.width, c.height);
  }

  int? _cornerAt(Offset local) {
    if (_boxSize.width <= 0 || _boxSize.height <= 0) return null;
    final p = Offset(local.dx / _boxSize.width, local.dy / _boxSize.height);
    final corners = [
      _crop.topLeft,
      _crop.topRight,
      _crop.bottomRight,
      _crop.bottomLeft,
    ];
    for (var i = 0; i < corners.length; i++) {
      if ((corners[i] - p).distance <= _hitRadius) return i;
    }
    if (_crop.contains(p)) return -1;
    return null;
  }

  void _onPanStart(DragStartDetails details) {
    _dragCorner = _cornerAt(details.localPosition);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final corner = _dragCorner;
    if (corner == null || _boxSize.width <= 0 || _boxSize.height <= 0) return;
    final dx = details.delta.dx / _boxSize.width;
    final dy = details.delta.dy / _boxSize.height;
    var l = _crop.left;
    var t = _crop.top;
    var r = _crop.right;
    var b = _crop.bottom;
    if (corner == -1) {
      final w = r - l;
      final h = b - t;
      l = (l + dx).clamp(0.0, 1.0 - w);
      t = (t + dy).clamp(0.0, 1.0 - h);
      r = l + w;
      b = t + h;
    } else if (corner == 0) {
      l = (l + dx).clamp(0.0, r - _minSize);
      t = (t + dy).clamp(0.0, b - _minSize);
    } else if (corner == 1) {
      r = (r + dx).clamp(l + _minSize, 1.0);
      t = (t + dy).clamp(0.0, b - _minSize);
    } else if (corner == 2) {
      r = (r + dx).clamp(l + _minSize, 1.0);
      b = (b + dy).clamp(t + _minSize, 1.0);
    } else if (corner == 3) {
      l = (l + dx).clamp(0.0, r - _minSize);
      b = (b + dy).clamp(t + _minSize, 1.0);
    }
    setState(() {
      _crop = Rect.fromLTRB(l, t, r, b);
    });
  }

  void _onPanEnd(DragEndDetails details) {
    _dragCorner = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final media = MediaQuery.sizeOf(context);
    final w = math.min(620.0, math.max(240.0, media.width - 32));
    final h = math.min(760.0, math.max(320.0, media.height - 64));
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: SizedBox(
        width: w,
        height: h,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Кадрирование страницы',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Text(
                'Потяните за уголки рамки или переместите её целиком. Снаружи рамки будет обрезано.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final aspect =
                        widget.imageWidth > 0 && widget.imageHeight > 0
                        ? widget.imageWidth / widget.imageHeight
                        : 1.0;
                    var dw = constraints.maxWidth;
                    var dh = dw / aspect;
                    if (dh > constraints.maxHeight) {
                      dh = constraints.maxHeight;
                      dw = dh * aspect;
                    }
                    _boxSize = Size(dw, dh);
                    return Center(
                      child: Semantics(
                        label: 'Область кадрирования',
                        hint: 'Перетаскивайте уголки рамки или используйте кнопки «Поля 5%» и «Поля 10%»',
                        child: SizedBox(
                          width: dw,
                          height: dh,
                          child: GestureDetector(
                            key: const ValueKey('crop-canvas'),
                            behavior: HitTestBehavior.opaque,
                            onPanStart: _onPanStart,
                            onPanUpdate: _onPanUpdate,
                            onPanEnd: _onPanEnd,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.memory(
                                    widget.imageBytes,
                                    fit: BoxFit.fill,
                                    gaplessPlayback: true,
                                  ),
                                  CustomPaint(
                                    painter: _CropOverlayPainter(crop: _crop),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => setState(
                      () => _crop = const Rect.fromLTRB(0.05, 0.05, 0.95, 0.95),
                    ),
                    child: const Text('Поля 5%'),
                  ),
                  TextButton(
                    onPressed: () => setState(
                      () => _crop = const Rect.fromLTRB(0.10, 0.10, 0.90, 0.90),
                    ),
                    child: const Text('Поля 10%'),
                  ),
                  TextButton(
                    onPressed: () =>
                        setState(() => _crop = const Rect.fromLTWH(0, 0, 1, 1)),
                    child: const Text('Сбросить'),
                  ),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Отмена'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(
                      ScanCrop(
                        left: _crop.left,
                        top: _crop.top,
                        width: _crop.width,
                        height: _crop.height,
                      ).clamped(),
                    ),
                    child: const Text('Применить'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  _CropOverlayPainter({required this.crop});
  final Rect crop;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(
      crop.left * size.width,
      crop.top * size.height,
      crop.width * size.width,
      crop.height * size.height,
    );
    final overlay = Path()
      ..addRect(Offset.zero & size)
      ..addRect(r)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(overlay, Paint()..color = Colors.black54);
    final border = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRect(r, border);
    final grid = Paint()
      ..color = Colors.white54
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = r.left + r.width * i / 3;
      canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), grid);
      final y = r.top + r.height * i / 3;
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), grid);
    }
    final handleFill = Paint()..color = Colors.white;
    final handleBorder = Paint()
      ..color = Colors.black87
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final corner in [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft]) {
      canvas.drawCircle(corner, 8, handleFill);
      canvas.drawCircle(corner, 8, handleBorder);
    }
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) =>
      oldDelegate.crop != crop;
}

/// Four-corner perspective correction dialog. Shows the oriented/rotated page
/// (no filter applied) and prefills corners from automatic document detection
/// or the previously applied quad. Dragging corners updates a live preview
/// polygon with thirds guides; applying warps the page projectively.
class _PerspectivePageDialog extends StatefulWidget {
  const _PerspectivePageDialog({
    required this.imageBytes,
    required this.imageWidth,
    required this.imageHeight,
    this.initialQuad,
    this.detectedQuad,
  });

  final Uint8List imageBytes;
  final int imageWidth;
  final int imageHeight;
  final ScanQuad? initialQuad;
  final ScanQuad? detectedQuad;

  @override
  State<_PerspectivePageDialog> createState() => _PerspectivePageDialogState();
}

class _PerspectivePageDialogState extends State<_PerspectivePageDialog> {
  static const _hitRadiusPx = 34.0;
  late List<Offset> _points;
  int? _dragIndex;
  Size _boxSize = Size.zero;
  String? _error;

  static List<Offset> _fromQuad(ScanQuad? quad) => quad == null
      ? const [Offset(0, 0), Offset(1, 0), Offset(1, 1), Offset(0, 1)]
      : [for (final p in quad.points) Offset(p.x, p.y)];

  @override
  void initState() {
    super.initState();
    final base = widget.initialQuad ?? widget.detectedQuad;
    _points = _fromQuad(base);
  }

  int? _cornerAt(Offset local) {
    if (_boxSize.width <= 0 || _boxSize.height <= 0) return null;
    int? best;
    var bestDist = double.infinity;
    for (var i = 0; i < _points.length; i++) {
      final pos = Offset(
        _points[i].dx * _boxSize.width,
        _points[i].dy * _boxSize.height,
      );
      final d = (pos - local).distance;
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return bestDist <= _hitRadiusPx ? best : null;
  }

  void _onPanStart(DragStartDetails details) {
    _dragIndex = _cornerAt(details.localPosition);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final i = _dragIndex;
    if (i == null || _boxSize.width <= 0 || _boxSize.height <= 0) return;
    final dx = details.delta.dx / _boxSize.width;
    final dy = details.delta.dy / _boxSize.height;
    setState(() {
      final next = List<Offset>.of(_points);
      next[i] = Offset(
        (_points[i].dx + dx).clamp(0.0, 1.0),
        (_points[i].dy + dy).clamp(0.0, 1.0),
      );
      _points = next;
      _error = null;
    });
  }

  void _onPanEnd(DragEndDetails details) {
    _dragIndex = null;
  }

  void _apply() {
    final quad = ScanQuad(
      topLeft: ScanPoint(_points[0].dx, _points[0].dy),
      topRight: ScanPoint(_points[1].dx, _points[1].dy),
      bottomRight: ScanPoint(_points[2].dx, _points[2].dy),
      bottomLeft: ScanPoint(_points[3].dx, _points[3].dy),
    ).clamped();
    if (!quad.isFull && !quad.isValid) {
      setState(
        () => _error = 'Углы должны идти по часовой стрелке: верх-лево → верх-право → низ-право → низ-лево.',
      );
      return;
    }
    Navigator.of(context).pop(quad);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final media = MediaQuery.sizeOf(context);
    final w = math.min(640.0, math.max(240.0, media.width - 32));
    final h = math.min(780.0, math.max(340.0, media.height - 64));
    final hasAuto = widget.detectedQuad != null;
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: SizedBox(
        width: w,
        height: h,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Выравнивание перспективы',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Text(
                hasAuto
                    ? 'Углы листа определены автоматически. Перетащите маркеры к четырём углам документа и нажмите «Применить».'
                    : 'Перетащите четыре маркера к углам листа на фото. Прямоугольная рамка станет ровной страницей.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final aspect =
                        widget.imageWidth > 0 && widget.imageHeight > 0
                        ? widget.imageWidth / widget.imageHeight
                        : 1.0;
                    var dw = constraints.maxWidth;
                    var dh = dw / aspect;
                    if (dh > constraints.maxHeight) {
                      dh = constraints.maxHeight;
                      dw = dh * aspect;
                    }
                    _boxSize = Size(dw, dh);
                    return Center(
                      child: Semantics(
                        label: 'Область выравнивания перспективы',
                        hint: 'Перетаскивайте четыре угловых маркера к границам документа',
                        child: SizedBox(
                          width: dw,
                          height: dh,
                          child: GestureDetector(
                            key: const ValueKey('perspective-canvas'),
                            behavior: HitTestBehavior.opaque,
                            onPanStart: _onPanStart,
                            onPanUpdate: _onPanUpdate,
                            onPanEnd: _onPanEnd,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.memory(
                                    widget.imageBytes,
                                    fit: BoxFit.fill,
                                    gaplessPlayback: true,
                                  ),
                                  CustomPaint(
                                    painter: _PerspectiveOverlayPainter(
                                      points: _points,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (hasAuto)
                    TextButton(
                      onPressed: () => setState(
                        () => _points = _fromQuad(widget.detectedQuad),
                      ),
                      child: const Text('По автоопределению'),
                    ),
                  TextButton(
                    onPressed: () => setState(() => _points = _fromQuad(null)),
                    child: const Text('Сбросить'),
                  ),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Отмена'),
                  ),
                  FilledButton(
                    onPressed: _apply,
                    child: const Text('Применить'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PerspectiveOverlayPainter extends CustomPainter {
  _PerspectiveOverlayPainter({required this.points});
  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = [
      for (final p in points) Offset(p.dx * size.width, p.dy * size.height),
    ];
    final polygon = Path()..addPolygon(pts, true);
    final overlay = Path()
      ..addRect(Offset.zero & size)
      ..addPath(polygon, Offset.zero)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(overlay, Paint()..color = Colors.black54);
    final border = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawPath(polygon, border);
    final grid = Paint()
      ..color = Colors.white54
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final t = i / 3;
      final top = Offset.lerp(pts[0], pts[1], t)!;
      final bottom = Offset.lerp(pts[3], pts[2], t)!;
      canvas.drawLine(top, bottom, grid);
      final left = Offset.lerp(pts[0], pts[3], t)!;
      final right = Offset.lerp(pts[1], pts[2], t)!;
      canvas.drawLine(left, right, grid);
    }
    final handleFill = Paint()..color = Colors.white;
    final handleBorder = Paint()
      ..color = Colors.black87
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final p in pts) {
      canvas.drawCircle(p, 9, handleFill);
      canvas.drawCircle(p, 9, handleBorder);
    }
  }

  @override
  bool shouldRepaint(covariant _PerspectiveOverlayPainter oldDelegate) {
    if (oldDelegate.points.length != points.length) return true;
    for (var i = 0; i < points.length; i++) {
      if ((oldDelegate.points[i] - points[i]).distanceSquared > 1e-8) {
        return true;
      }
    }
    return false;
  }
}
