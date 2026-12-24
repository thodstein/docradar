import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_version.dart';
import '../core/webauth/web_crypto.dart';
import 'web_api_client.dart';
import 'web_dom.dart';

const _bg = Color(0xFF0B1518);
const _panel = Color(0xFF122226);
const _accent = Color(0xFF14B8A6);
const _red = Color(0xFFDC2626);
const _amber = Color(0xFFD97706);
const _green = Color(0xFF16A34A);
const _blue = Color(0xFF2563EB);

/// DocRadar Web client (W2). Everything sensitive lives in Dart variables in
/// RAM only — there is no localStorage/IndexedDB usage, no cookies and no
/// plaintext download cache. Closing the tab or idle timeout wipes keys and
/// revokes the session.
class DocRadarWebApp extends StatelessWidget {
  const DocRadarWebApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DocRadar Web',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: _bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _accent,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const WebClientHome(),
    );
  }
}

class WebClientHome extends StatefulWidget {
  const WebClientHome({super.key});

  @override
  State<WebClientHome> createState() => _WebClientHomeState();
}

class _WebClientHomeState extends State<WebClientHome> {
  final WebApiClient _api = WebApiClient();
  final TextEditingController _pin = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  // Memory-only session material (wiped on lock/logout).
  String? _token;
  Uint8List? _dek;
  Uint8List? _webKey;
  WebVaultMeta? _meta;
  List<Map<String, dynamic>> _documents = const [];
  List<Map<String, dynamic>> _folders = const [];
  Map<String, dynamic> _stats = const {};
  List<Map<String, dynamic>> _searchResults = const [];
  String _query = '';
  bool _searching = false;
  String? _selectedFolderId;
  bool _inboxOnly = false;
  int _idleMinutes = 10;
  int _idleMinutesChoice = 10;
  bool _idleChoiceTouched = false;
  DateTime _lastActivity = DateTime.now();
  int _sessionEpoch = 0;
  Timer? _idleTimer;
  bool _busy = false;
  String? _error;
  String? _info;
  JSFunction? _beforeUnload;
  void Function()? _disposeDrop;

  // Detailed document view.
  Map<String, dynamic>? _detail;
  bool _detailLoading = false;
  int _searchSeq = 0;
  int _detailSeq = 0;
  Map<String, List<String>> _previewUrls = {};
  final Set<String> _loadingPreviews = {};
  bool _dragging = false;

  bool get _unlocked => _token != null && _dek != null && _webKey != null;

  @override
  void initState() {
    super.initState();
    _beforeUnload = WebDom.installBeforeUnload(() {
      final token = _token;
      if (token != null) WebDom.sendLogoutBeacon(token);
      _wipeKeys();
      _pin.clear();
      _password.clear();
      WebDom.scrubTextInputs();
    });
    _disposeDrop = WebDom.installFileDrop(
      (name, mime, bytes) async {
        await _uploadFile(name, mime, bytes);
      },
      (dragging) {
        if (mounted) setState(() => _dragging = dragging);
      },
    );
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    _idleTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_unlocked) return;
      final elapsed = DateTime.now().difference(_lastActivity);
      if (elapsed >= Duration(minutes: _idleMinutes)) {
        unawaited(_lock(message: 'Сессия заблокирована по неактивности.'));
      }
    });
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    final listener = _beforeUnload;
    if (listener != null) WebDom.removeBeforeUnload(listener);
    _disposeDrop?.call();
    _revokeAllPreviews();
    _wipeKeys();
    _pin.clear();
    _password.clear();
    _pin.dispose();
    _password.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _markActivity() => _lastActivity = DateTime.now();

  bool _onHardwareKey(KeyEvent event) {
    _markActivity();
    return false;
  }

  void _wipeKeys() {
    final dek = _dek;
    if (dek != null) dek.fillRange(0, dek.length, 0);
    final key = _webKey;
    if (key != null) key.fillRange(0, key.length, 0);
    _dek = null;
    _webKey = null;
    _token = null;
  }

  void _revokeAllPreviews() {
    for (final urls in _previewUrls.values) {
      for (final url in urls) {
        WebDom.revokeUrl(url);
      }
    }
    _previewUrls = {};
    _loadingPreviews.clear();
  }

  Future<void> _lock({String? message}) async {
    _sessionEpoch++;
    final token = _token;
    _revokeAllPreviews();
    _wipeKeys();
    // Drop focus so Flutter Web removes/clears its hidden editing <input>
    // elements that could otherwise retain the typed PIN/password in DOM RAM.
    FocusManager.instance.primaryFocus?.unfocus();
    _pin.clear();
    _password.clear();
    WebDom.scrubTextInputs();
    // Hide decrypted UI material immediately; network logout is best-effort
    // and must never keep the unlocked screen visible while timing out.
    if (mounted) {
      setState(() {
        _meta = null;
        _documents = const [];
        _folders = const [];
        _stats = const {};
        _searchResults = const [];
        _query = '';
        _detail = null;
        _detailLoading = false;
        _selectedFolderId = null;
        _inboxOnly = false;
        _idleMinutes = 10;
        _idleMinutesChoice = 10;
        _idleChoiceTouched = false;
        _busy = false;
        _searching = false;
        _error = null;
        _info = message;
        _previewUrls = {};
        _loadingPreviews.clear();
        _search.clear();
        _password.clear();
        _pin.clear();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WebDom.scrubTextInputs();
      });
    }
    if (token != null && token.isNotEmpty) {
      unawaited(_api.logout(token));
    }
  }

  Future<void> _handleApiError(WebApiException e, {String? fallback}) async {
    if (!mounted) return;
    if (e.status == 401) {
      await _lock(message: 'Сессия истекла. Войдите заново.');
    } else {
      setState(() => _error = fallback ?? e.message);
    }
  }

  Future<void> _login() async {
    if (_busy) return;
    final pin = _pin.text.trim();
    final password = _password.text;
    if (pin.length < 4) {
      setState(() => _error = 'Введите PIN-код веб-сессии с компьютера.');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = 'Введите мастер-пароль хранилища.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    Uint8List? dek;
    final epoch = ++_sessionEpoch;
    try {
      final meta = await _api.prepare(pin);
      if (!mounted || epoch != _sessionEpoch) return;
      // Argon2id derivation and DEK unwrapping stay entirely in browser RAM.
      dek = await WebApiClient.unlockDek(masterPassword: password, meta: meta);
      if (!mounted || epoch != _sessionEpoch) {
        dek.fillRange(0, dek.length, 0);
        return;
      }
      final token = await _api.login(pin);
      if (!mounted || epoch != _sessionEpoch) {
        dek.fillRange(0, dek.length, 0);
        return;
      }
      final webKey = _cryptoWebKey(dek);
      final serverIdle = meta.idleTimeoutMinutes;
      final allowedIdle = [
        for (final v in const [3, 5, 10, 30])
          if (v <= serverIdle) v,
      ];
      final fallbackIdle = allowedIdle.isEmpty ? serverIdle : allowedIdle.last;
      if (!_idleChoiceTouched || !allowedIdle.contains(_idleMinutesChoice)) {
        _idleMinutesChoice = fallbackIdle;
      }
      FocusManager.instance.primaryFocus?.unfocus();
      _password.clear();
      _pin.clear();
      WebDom.scrubTextInputs();
      setState(() {
        _meta = meta;
        _dek = dek;
        _webKey = webKey;
        _token = token;
        // Honour the user's explicit tab choice, else the PC web setting.
        _idleMinutes = _idleMinutesChoice;
        _lastActivity = DateTime.now();
        _password.clear();
        _pin.clear();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WebDom.scrubTextInputs();
      });
      await _loadBootstrap();
    } on WebApiException catch (e) {
      if (dek != null && !identical(dek, _dek)) {
        dek.fillRange(0, dek.length, 0);
      }
      if (_token != null) {
        await _lock(message: e.message);
        return;
      }
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (dek != null && !identical(dek, _dek)) {
        dek.fillRange(0, dek.length, 0);
      }
      if (_token != null) {
        await _lock(message: 'Не удалось загрузить хранилище. Войдите заново.');
        return;
      }
      if (mounted) {
        setState(() => _error = 'Не удалось войти. Проверьте PIN и пароль.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Uint8List _cryptoWebKey(Uint8List dek) => WebCrypto.webApiKeyFromDek(dek);

  List<int> get _allowedIdleChoices {
    final serverMax = _meta?.idleTimeoutMinutes ?? 10;
    final out = <int>[
      for (final v in const [3, 5, 10, 30])
        if (v <= serverMax) v,
    ];
    if (out.isEmpty) out.add(serverMax);
    return out;
  }

  Future<void> _loadBootstrap() async {
    final webKey = _webKey;
    final token = _token;
    if (webKey == null || token == null) return;
    final epoch = _sessionEpoch;
    try {
      final data = await _api.getEncrypted('/api/v1/vault', webKey, token);
      if (!mounted || epoch != _sessionEpoch) return;
      final map = (data as Map).cast<String, dynamic>();
      setState(() {
        _documents = [
          for (final raw in (map['documents'] as List? ?? const []))
            (raw as Map).cast<String, dynamic>(),
        ];
        _folders = [
          for (final raw in (map['folders'] as List? ?? const []))
            (raw as Map).cast<String, dynamic>(),
        ];
        _stats = ((map['stats'] as Map?) ?? const {}).cast<String, dynamic>();
        _error = null;
      });
    } on WebApiException catch (e) {
      if (!mounted) return;
      if (e.status == 401) {
        await _lock(message: 'Сессия истекла. Войдите заново.');
      } else {
        setState(() => _error = e.message);
      }
    } catch (_) {
      if (!mounted) return;
      await _lock(message: 'Не удалось загрузить данные. Войдите заново.');
    }
  }

  Future<void> _runSearch() async {
    final query = _search.text.trim();
    final seq = ++_searchSeq;
    setState(() {
      _query = query;
      _searching = true;
    });
    if (query.isEmpty) {
      setState(() {
        _searchResults = const [];
        _searching = false;
      });
      return;
    }
    final webKey = _webKey;
    final token = _token;
    if (webKey == null || token == null) return;
    final epoch = _sessionEpoch;
    try {
      final data = await _api.getEncrypted(
        '/api/v1/search',
        webKey,
        token,
        query: {'q': query},
      );
      if (!mounted || epoch != _sessionEpoch || seq != _searchSeq) return;
      setState(() {
        _searchResults = [
          for (final raw in ((data as Map)['items'] as List? ?? const []))
            (raw as Map).cast<String, dynamic>(),
        ];
      });
    } on WebApiException catch (e) {
      if (epoch == _sessionEpoch && seq == _searchSeq) {
        await _handleApiError(e);
      }
    } finally {
      if (mounted && seq == _searchSeq) {
        setState(() => _searching = false);
      }
    }
  }

  Set<String> _folderDescendants(String id) {
    final result = <String>{id};
    var changed = true;
    while (changed) {
      changed = false;
      for (final f in _folders) {
        final fid = (f['id'] ?? '').toString();
        final parent = (f['parent_id'] ?? '').toString();
        if (parent.isNotEmpty && result.contains(parent) && result.add(fid)) {
          changed = true;
        }
      }
    }
    return result;
  }

  List<Map<String, dynamic>> get _visibleDocuments {
    final source = _query.isNotEmpty ? _searchResults : _documents;
    if (_query.isNotEmpty) return source;
    if (_inboxOnly) {
      return source.where((d) => d['is_inbox'] == true).toList();
    }
    final folder = _selectedFolderId;
    if (folder == null) return source;
    final ids = _folderDescendants(folder);
    return source
        .where((d) => ids.contains((d['folder_id'] ?? '').toString()))
        .toList();
  }

  Future<void> _openDocument(String id) async {
    final webKey = _webKey;
    final token = _token;
    if (webKey == null || token == null) return;
    final epoch = _sessionEpoch;
    final seq = ++_detailSeq;
    _revokeAllPreviews();
    setState(() {
      _detailLoading = true;
      _error = null;
      _detail = null;
      _previewUrls = {};
      _loadingPreviews.clear();
    });
    try {
      final data = await _api.getEncrypted(
        '/api/v1/documents/$id',
        webKey,
        token,
      );
      if (!mounted || epoch != _sessionEpoch || seq != _detailSeq) return;
      setState(() => _detail = (data as Map).cast<String, dynamic>());
    } on WebApiException catch (e) {
      if (!mounted || epoch != _sessionEpoch || seq != _detailSeq) return;
      if (e.status == 401) {
        await _lock(message: 'Сессия истекла. Войдите заново.');
      } else {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted && epoch == _sessionEpoch && seq == _detailSeq) {
        setState(() => _detailLoading = false);
      }
    }
  }

  Future<void> _loadPreviewsFor(Map<String, dynamic> att) async {
    final webKey = _webKey;
    final token = _token;
    if (webKey == null || token == null) return;
    final id = (att['id'] ?? '').toString();
    final blobUuid = (att['blob_uuid'] ?? '').toString();
    final pages = ((att['page_count'] as num?)?.toInt() ?? 1).clamp(1, 40);
    if (_loadingPreviews.contains(id)) return;
    final epoch = _sessionEpoch;
    setState(() => _loadingPreviews.add(id));
    final urls = <String>[];
    try {
      for (var page = 0; page < pages; page++) {
        final bytes = await _api.pagePreview(
          blobUuid: blobUuid,
          page: page,
          webKey: webKey,
          token: token,
        );
        if (epoch != _sessionEpoch) {
          bytes.fillRange(0, bytes.length, 0);
          for (final u in urls) {
            WebDom.revokeUrl(u);
          }
          return;
        }
        // The embedded server always renders encrypted previews as WebP.
        urls.add(WebDom.createBlobUrl(bytes, 'image/webp'));
        bytes.fillRange(0, bytes.length, 0);
      }
      if (!mounted || epoch != _sessionEpoch) {
        for (final u in urls) {
          WebDom.revokeUrl(u);
        }
        return;
      }
      final old = _previewUrls[id] ?? const <String>[];
      for (final u in old) {
        WebDom.revokeUrl(u);
      }
      setState(
        () => _previewUrls = {..._previewUrls, id: List<String>.of(urls)},
      );
      urls.clear();
    } on WebApiException catch (e) {
      for (final u in urls) {
        WebDom.revokeUrl(u);
      }
      await _handleApiError(
        e,
        fallback: 'Не удалось расшифровать страницы в браузере.',
      );
    } catch (_) {
      for (final u in urls) {
        WebDom.revokeUrl(u);
      }
      if (mounted) {
        setState(() => _error = 'Не удалось расшифровать страницы в браузере.');
      }
    } finally {
      if (mounted) setState(() => _loadingPreviews.remove(id));
    }
  }

  Future<void> _downloadOriginal(Map<String, dynamic> att) async {
    final dek = _dek;
    final token = _token;
    if (dek == null || token == null) return;
    final epoch = _sessionEpoch;
    try {
      final bytes = await _api.originalDecrypted(
        blobUuid: (att['blob_uuid'] ?? '').toString(),
        dek: dek,
        token: token,
      );
      if (epoch != _sessionEpoch) {
        bytes.fillRange(0, bytes.length, 0);
        return;
      }
      final name = (att['filename'] ?? 'document.bin').toString();
      final mime = (att['mime_type'] ?? 'application/octet-stream').toString();
      WebDom.downloadBytes(name, bytes, mime);
      bytes.fillRange(0, bytes.length, 0);
    } on WebApiException catch (e) {
      await _handleApiError(
        e,
        fallback: 'Не удалось расшифровать файл в браузере.',
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Не удалось расшифровать файл в браузере.');
      }
    }
  }

  Future<void> _export(List<String> ids, String format) async {
    final webKey = _webKey;
    final token = _token;
    if (webKey == null || token == null || ids.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final epoch = _sessionEpoch;
    try {
      final file = await _api.exportBundle(
        documentIds: ids,
        format: format,
        webKey: webKey,
        token: token,
      );
      if (!mounted || epoch != _sessionEpoch) {
        file.bytes.fillRange(0, file.bytes.length, 0);
        return;
      }
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final stamp =
          '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}';
      WebDom.downloadBytes(
        'DocRadar_package_$stamp.${file.format}',
        file.bytes,
        file.mimeType,
      );
      file.bytes.fillRange(0, file.bytes.length, 0);
      if (mounted) setState(() => _info = 'Пакет сформирован и скачан.');
    } on WebApiException catch (e) {
      await _handleApiError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickAndUpload() async {
    try {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      if (picked.isEmpty) return;
      for (final f in picked) {
        final bytes = await f.readAsBytes();
        try {
          final ext = (f.extension ?? '').toLowerCase();
          final mime = ext == 'pdf'
              ? 'application/pdf'
              : ext == 'png'
              ? 'image/png'
              : (ext == 'jpg' || ext == 'jpeg')
              ? 'image/jpeg'
              : 'application/octet-stream';
          await _uploadFile(f.name, mime, bytes);
        } finally {
          bytes.fillRange(0, bytes.length, 0);
        }
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Не удалось выбрать файл.');
    }
  }

  Future<void> _uploadFile(String name, String mime, Uint8List bytes) async {
    final dek = _dek;
    final webKey = _webKey;
    final token = _token;
    if (dek == null || webKey == null || token == null) {
      bytes.fillRange(0, bytes.length, 0);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = 'Шифрование и загрузка: $name…';
    });
    final epoch = _sessionEpoch;
    try {
      // The file is encrypted in browser RAM before it leaves the computer.
      await _api.uploadEncrypted(
        plainBytes: bytes,
        filename: name,
        mimeType: mime,
        folderId: _inboxOnly ? null : _selectedFolderId,
        dek: dek,
        webKey: webKey,
        token: token,
      );
      if (!mounted || epoch != _sessionEpoch) return;
      await _loadBootstrap();
      if (mounted && epoch == _sessionEpoch) {
        setState(() => _info = 'Файл зашифрован и добавлен: $name');
      }
    } on WebApiException catch (e) {
      await _handleApiError(e);
    } catch (_) {
      if (mounted) setState(() => _error = 'Не удалось загрузить файл.');
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      if (mounted) setState(() => _busy = false);
    }
  }

  String _docDate(dynamic ms) {
    if (ms is! num) return '—';
    final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }

  Color _statusColor(String status) => switch (status) {
    'overdue' => _red,
    'critical' => _amber,
    'warning' => const Color(0xFFEAB308),
    'inProgress' => _blue,
    'ok' => _green,
    _ => Colors.blueGrey,
  };

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () {
          if (_unlocked) _searchFocus.requestFocus();
        },
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          _markActivity();
          return KeyEventResult.ignored;
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _markActivity(),
          onPointerMove: (_) => _markActivity(),
          onPointerSignal: (_) => _markActivity(),
          child: Stack(
            children: [
              _unlocked ? _buildWorkspace() : _buildLogin(),
              if (_dragging && _unlocked)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      color: _accent.withValues(alpha: 0.15),
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: _panel,
                          border: Border.all(color: _accent, width: 2),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Text(
                          'Отпустите файл — он будет зашифрован в браузере и добавлен в DocRadar',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLogin() {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Container(
              padding: const EdgeInsets.all(26),
              decoration: BoxDecoration(
                color: _panel,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.radar_rounded, color: _accent, size: 34),
                      SizedBox(width: 10),
                      Text(
                        'DocRadar Web',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Zero-Knowledge доступ к домашнему хранилищу. Мастер-пароль и ключ DEK расшифровываются только в оперативной памяти браузера и не передаются на сервер.',
                    style: TextStyle(color: Colors.white70, height: 1.4),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _pin,
                    keyboardType: TextInputType.number,
                    enabled: !_busy,
                    decoration: const InputDecoration(
                      labelText: 'PIN-код веб-сессии (с компьютера)',
                      prefixIcon: Icon(Icons.pin_rounded),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    enabled: !_busy,
                    onSubmitted: (_) => _login(),
                    decoration: const InputDecoration(
                      labelText: 'Мастер-пароль хранилища',
                      prefixIcon: Icon(Icons.password_rounded),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: _idleMinutesChoice,
                    decoration: const InputDecoration(
                      labelText: 'Автоблокировка вкладки',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final v in _allowedIdleChoices)
                        DropdownMenuItem(
                          value: v,
                          child: Text(switch (v) {
                            3 => '3 минуты',
                            5 => '5 минут',
                            10 => '10 минут',
                            30 => '30 минут',
                            _ => '$v мин.',
                          }),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) {
                            if (v != null) {
                              setState(() {
                                _idleMinutesChoice = v;
                                _idleChoiceTouched = true;
                              });
                            }
                          },
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(color: Color(0xFFFCA5A5)),
                    ),
                  ],
                  if (_info != null) ...[
                    const SizedBox(height: 12),
                    Text(_info!, style: const TextStyle(color: _accent)),
                  ],
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _busy ? null : _login,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.lock_open_rounded),
                    label: Text(_busy ? 'Расшифровка…' : 'Войти в хранилище'),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Данные не кэшируются на диске рабочего ПК. При закрытии вкладки сессия отзывается, ключи зануляются.',
                    style: TextStyle(fontSize: 12, color: Colors.white54),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWorkspace() {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _panel,
        title: Row(
          children: [
            const Icon(Icons.radar_rounded, color: _accent, size: 22),
            const SizedBox(width: 8),
            const Text('DocRadar Web'),
            const SizedBox(width: 16),
            if ((_meta?.deviceName ?? '').isNotEmpty)
              Text(
                _meta!.deviceName,
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
          ],
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: _busy || _visibleDocuments.isEmpty
                ? null
                : () => _showExportDialog(
                    _visibleDocuments
                        .map((d) => (d['id'] ?? '').toString())
                        .where((e) => e.isNotEmpty)
                        .toList(),
                  ),
            icon: const Icon(Icons.archive_outlined, size: 17),
            label: const Text('Экспорт пакета'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickAndUpload,
            icon: const Icon(Icons.upload_file_rounded, size: 17),
            label: const Text('Загрузить'),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () => _lock(),
            icon: const Icon(Icons.lock_rounded, size: 17),
            label: const Text('Заблокировать'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (_error != null)
            Container(
              width: double.infinity,
              color: const Color(0xFF7F1D1D),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(_error!, style: const TextStyle(color: Colors.white)),
            ),
          if (_info != null)
            Container(
              width: double.infinity,
              color: const Color(0xFF115E59),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(_info!, style: const TextStyle(color: Colors.white)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    onSubmitted: (_) => _runSearch(),
                    onChanged: (_) {
                      if (_search.text.trim().isEmpty && _query.isNotEmpty) {
                        _runSearch();
                      }
                    },
                    decoration: InputDecoration(
                      hintText: 'Глобальный поиск: реквизиты, теги, папки, OCR-текст (Ctrl+K)',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: IconButton(
                        tooltip: 'Найти',
                        onPressed: _runSearch,
                        icon: _searching
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.arrow_forward_rounded),
                      ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _loadBootstrap,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Обновить'),
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 250, child: _buildFolders()),
                const VerticalDivider(width: 1),
                Expanded(child: _buildDocumentList()),
                if (_detail != null || _detailLoading) ...[
                  const VerticalDivider(width: 1),
                  SizedBox(width: 430, child: _buildDetail()),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFolders() {
    final roots = _folders
        .where((f) => (f['parent_id'] ?? '').toString().isEmpty)
        .toList();
    Widget tile({
      required String label,
      required IconData icon,
      required bool selected,
      required VoidCallback onTap,
      int depth = 0,
    }) => Padding(
      padding: EdgeInsets.only(left: depth * 14.0, top: 2, bottom: 2),
      child: ListTile(
        dense: true,
        selected: selected,
        selectedTileColor: _accent.withValues(alpha: 0.16),
        leading: Icon(icon, size: 18),
        title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        onTap: onTap,
      ),
    );
    List<Widget> buildTree(Map<String, dynamic> folder, int depth) {
      final id = (folder['id'] ?? '').toString();
      final children = _folders
          .where((f) => (f['parent_id'] ?? '').toString() == id)
          .toList();
      return [
        tile(
          label: (folder['name'] ?? '').toString(),
          icon: Icons.folder_outlined,
          selected: _selectedFolderId == id && !_inboxOnly,
          depth: depth,
          onTap: () {
            setState(() {
              _selectedFolderId = id;
              _inboxOnly = false;
              _query = '';
              _search.clear();
              _searchResults = const [];
            });
          },
        ),
        for (final child in children) ...buildTree(child, depth + 1),
      ];
    }

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      children: [
        tile(
          label: 'Все документы',
          icon: Icons.all_inbox_rounded,
          selected: _selectedFolderId == null && !_inboxOnly && _query.isEmpty,
          onTap: () => setState(() {
            _selectedFolderId = null;
            _inboxOnly = false;
            _query = '';
            _search.clear();
            _searchResults = const [];
          }),
        ),
        tile(
          label: 'Inbox',
          icon: Icons.inbox_rounded,
          selected: _inboxOnly,
          onTap: () => setState(() {
            _inboxOnly = true;
            _selectedFolderId = null;
            _query = '';
            _search.clear();
            _searchResults = const [];
          }),
        ),
        const Divider(),
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 6, 12, 4),
          child: Text(
            'АРХИВ',
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 1.2,
              color: Colors.white54,
            ),
          ),
        ),
        for (final root in roots) ...buildTree(root, 0),
        const Divider(),
        tile(
          label: 'Релизы GitHub',
          icon: Icons.new_releases_outlined,
          selected: false,
          onTap: _showReleases,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
          child: Text(
            'Версия $appVersionName ($appVersionCode)',
            style: const TextStyle(fontSize: 11, color: Colors.white38),
          ),
        ),
      ],
    );
  }

  Future<void> _showReleases() async {
    final webKey = _webKey;
    final token = _token;
    if (webKey == null || token == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _WebReleasesDialog(
        api: _api,
        webKey: webKey,
        token: token,
        onError: _handleApiError,
      ),
    );
  }

  Widget _buildDocumentList() {
    final docs = _visibleDocuments;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
          child: Row(
            children: [
              _statChip('Всего', '${_stats['total'] ?? docs.length}', _blue),
              const SizedBox(width: 8),
              _statChip('Просрочено', '${_stats['overdue'] ?? 0}', _red),
              const SizedBox(width: 8),
              _statChip('Срочно', '${_stats['critical'] ?? 0}', _amber),
              const SizedBox(width: 8),
              _statChip('Скоро срок', '${_stats['warning'] ?? 0}', _green),
              const SizedBox(width: 12),
              Text(
                _query.isNotEmpty
                    ? 'Поиск: «$_query» · найдено ${docs.length}'
                    : 'Документов: ${docs.length}',
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
          ),
        ),
        Expanded(
          child: docs.isEmpty
              ? Center(
                  child: Text(
                    _query.isNotEmpty
                        ? 'Ничего не найдено.'
                        : 'Нет документов для отображения.',
                    style: const TextStyle(color: Colors.white60),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final d = docs[i];
                    final status = (d['status'] ?? '').toString();
                    return ListTile(
                      tileColor: _panel,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: const BorderSide(color: Colors.white10),
                      ),
                      leading: Container(
                        width: 8,
                        height: 38,
                        decoration: BoxDecoration(
                          color: _statusColor(status),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              (d['title'] ?? '').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (d['has_signature'] == true) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: _accent.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: const Text(
                                'ЭЦП',
                                style: TextStyle(fontSize: 10, color: _accent),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        [
                          (d['doc_type_title'] ?? '').toString(),
                          if ((d['doc_number'] ?? '').toString().isNotEmpty)
                            '№ ${d['doc_number']}',
                          if ((d['folder_name'] ?? '').toString().isNotEmpty)
                            '📁 ${d['folder_name']}',
                          'срок ${_docDate(d['due_date'])}',
                          if (d['due_date'] != null &&
                              d['days_left'] is num &&
                              (d['days_left'] as num) < 900000)
                            (d['days_left'] as num) < 0
                                ? 'просрочено на ${-(d['days_left'] as num)} дн.'
                                : 'осталось ${d['days_left']} дн.',
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: IconButton(
                        tooltip: 'Открыть карточку и расшифровать файлы',
                        icon: const Icon(Icons.visibility_outlined),
                        onPressed: () =>
                            _openDocument((d['id'] ?? '').toString()),
                      ),
                      onTap: () => _openDocument((d['id'] ?? '').toString()),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _statChip(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _buildDetail() {
    if (_detailLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final d = _detail!;
    final attachments = [
      for (final raw in (d['attachments'] as List? ?? const []))
        (raw as Map).cast<String, dynamic>(),
    ];
    final ocrText = (d['ocr_text'] ?? '').toString();
    final actions = [
      for (final raw in (d['action_items'] as List? ?? const []))
        (raw as Map).cast<String, dynamic>(),
    ];
    final status = (d['status'] ?? '').toString();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                (d['title'] ?? '').toString(),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Закрыть карточку',
              onPressed: () {
                _revokeAllPreviews();
                setState(() => _detail = null);
              },
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _statChip(
              (d['doc_type_title'] ?? '').toString(),
              (d['status_label'] ?? '').toString(),
              _statusColor(status),
            ),
            if ((d['doc_number'] ?? '').toString().isNotEmpty)
              _statChip('№', (d['doc_number'] ?? '').toString(), _blue),
            if ((d['issuer'] ?? '').toString().isNotEmpty)
              _statChip('Орган', (d['issuer'] ?? '').toString(), _accent),
            _statChip('Срок', _docDate(d['due_date']), _amber),
            if (_docDate(d['issue_date']) != '—')
              _statChip('Выдан', _docDate(d['issue_date']), _blue),
          ],
        ),
        if ((d['tags'] as List? ?? const []).isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Теги: ${(d['tags'] as List).join(', ')}',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
        ],
        if ((d['notes'] ?? '').toString().isNotEmpty) ...[
          const SizedBox(height: 10),
          const Text(
            'Примечание',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            (d['notes'] ?? '').toString(),
            style: const TextStyle(color: Colors.white70, height: 1.4),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Документы и ЭЦП',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => _showExportDialog([(d['id'] ?? '').toString()]),
              icon: const Icon(Icons.archive_outlined, size: 15),
              label: const Text('Экспорт'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (attachments.isEmpty)
          const Text('Вложений нет.', style: TextStyle(color: Colors.white60)),
        for (final att in attachments) _attachmentCard(att),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Пункты', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          for (final a in actions)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                a['status'] == 'done'
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked,
                size: 18,
                color: a['status'] == 'done' ? _green : Colors.white54,
              ),
              title: Text((a['description'] ?? '').toString()),
              subtitle: Text('срок ${_docDate(a['due_date'])}'),
            ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Текст OCR',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            OutlinedButton.icon(
              onPressed: ocrText.isEmpty
                  ? null
                  : () async {
                      await WebDom.copyText(ocrText);
                      if (mounted) {
                        setState(() => _info = 'Текст OCR скопирован.');
                      }
                    },
              icon: const Icon(Icons.copy_rounded, size: 15),
              label: const Text('Копировать OCR'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: _panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white10),
          ),
          child: SelectableText(
            ocrText.isEmpty ? 'OCR-текст ещё не распознан.' : ocrText,
            style: const TextStyle(fontSize: 12.5, height: 1.4),
          ),
        ),
      ],
    );
  }

  Widget _attachmentCard(Map<String, dynamic> att) {
    final id = (att['id'] ?? '').toString();
    final isSig = att['is_signature'] == true || att['role'] == 'signature';
    final urls = _previewUrls[id] ?? const <String>[];
    final loading = _loadingPreviews.contains(id);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                isSig
                    ? Icons.verified_user_outlined
                    : Icons.description_outlined,
                size: 18,
                color: isSig ? _accent : Colors.white70,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  (att['filename'] ?? '').toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (isSig)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: const Text(
                    'ЭЦП',
                    style: TextStyle(fontSize: 10, color: _accent),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'OCR: ${att['ocr_status'] ?? 'pending'} · страниц: ${att['page_count'] ?? 1}',
            style: const TextStyle(fontSize: 11, color: Colors.white54),
          ),
          if (!isSig) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: loading ? null : () => _loadPreviewsFor(att),
                  icon: loading
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.image_outlined, size: 15),
                  label: Text(loading ? 'Расшифровка…' : 'Показать страницы'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _downloadOriginal(att),
                  icon: const Icon(Icons.download_rounded, size: 15),
                  label: const Text('Скачать оригинал'),
                ),
              ],
            ),
            if (urls.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final url in urls)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      url,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Text(
                        'Не удалось отобразить страницу.',
                        style: TextStyle(color: Colors.white54),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _showExportDialog(List<String> ids) async {
    if (ids.isEmpty) return;
    final format = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Экспорт пакета'),
        content: Text(
          'Будет сформирован пакет для ${ids.length} документ(ов) на домашнем ПК, '
          'зашифрован и расшифрован в памяти браузера. Выберите формат:',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, 'pdf'),
            child: const Text('Единый PDF'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'zip'),
            child: const Text('ZIP-архив'),
          ),
        ],
      ),
    );
    if (format != null) await _export(ids, format);
  }
}

class _WebReleasesDialog extends StatefulWidget {
  const _WebReleasesDialog({
    required this.api,
    required this.webKey,
    required this.token,
    required this.onError,
  });

  final WebApiClient api;
  final Uint8List webKey;
  final String token;
  final Future<void> Function(WebApiException e, {String? fallback}) onError;

  @override
  State<_WebReleasesDialog> createState() => _WebReleasesDialogState();
}

class _WebReleasesDialogState extends State<_WebReleasesDialog> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(false));
  }

  Future<void> _load(bool refresh) async {
    if (_loading && _data != null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.api.releases(
        webKey: widget.webKey,
        token: widget.token,
        refresh: refresh,
      );
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } on WebApiException catch (e) {
      if (!mounted) return;
      if (e.status == 401) {
        Navigator.of(context).pop();
        await widget.onError(e);
        return;
      }
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Не удалось загрузить релизы.';
          _loading = false;
        });
      }
    }
  }

  String _date(dynamic millis) {
    if (millis is! num || millis <= 0) return 'дата не указана';
    final d = DateTime.fromMillisecondsSinceEpoch(millis.toInt()).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  String _size(dynamic bytes) {
    if (bytes is! num || bytes < 0) return '—';
    final b = bytes.toDouble();
    if (b < 1024) return '${b.toInt()} Б';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} КБ';
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} МБ';
  }

  bool _open(String url) {
    final ok = WebDom.openExternal(url);
    if (!ok) setState(() => _error = 'Не удалось открыть ссылку.');
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final width = (MediaQuery.sizeOf(context).width - 96).clamp(240.0, 740.0);
    final height = (MediaQuery.sizeOf(context).height - 180).clamp(
      280.0,
      560.0,
    );
    final releases = [
      for (final raw in (data?['releases'] as List? ?? const []))
        (raw as Map).cast<String, dynamic>(),
    ];
    final manifest = data?['latest_manifest'] is Map
        ? (data!['latest_manifest'] as Map).cast<String, dynamic>()
        : null;
    final dataError = (data?['error'] ?? '').toString().trim();
    final fromCache = data?['from_cache'] == true;
    final currentVersion = (data?['current_version'] ?? appVersionName)
        .toString();
    final currentBuild = data?['current_build'] ?? appVersionCode;
    final repo = (data?['repo'] ?? 'thodstein/docradar').toString();
    final fetchedAt = data?['fetched_at'];

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      title: Row(
        children: [
          const Icon(Icons.new_releases_rounded, color: _accent, size: 22),
          const SizedBox(width: 8),
          const Expanded(child: Text('Релизы GitHub')),
          IconButton(
            tooltip: 'Обновить релизы',
            onPressed: _loading ? null : () => _load(true),
            icon: _loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Закрыть',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      content: SizedBox(
        width: width,
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Текущая версия: $currentVersion (сборка $currentBuild) · $repo',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
            if (dataError.isNotEmpty || _error != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: const Color(0xFF7F1D1D),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  dataError.isNotEmpty
                      ? (releases.isEmpty
                            ? dataError
                            : 'Нет связи с GitHub — показаны сохранённые данные от ${_date(fetchedAt)}. $dataError')
                      : _error!,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                ),
              ),
            ] else if (fromCache && fetchedAt != null) ...[
              const SizedBox(height: 6),
              Text(
                'Показаны сохранённые данные кэша от ${_date(fetchedAt)}. Сеть на ПК используется только при обновлении списка или проверке обновлений.',
                style: const TextStyle(fontSize: 11, color: Colors.white60),
              ),
            ] else if (fetchedAt != null) ...[
              const SizedBox(height: 6),
              Text(
                'Обновлено: ${_date(fetchedAt)}',
                style: const TextStyle(fontSize: 11, color: Colors.white60),
              ),
            ],
            if (manifest != null && data?['update_available'] == true) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: _accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _accent.withValues(alpha: 0.4)),
                ),
                child: Text(
                  'Доступно обновление ${manifest['version']} (сборка ${manifest['build_number']}). Скачайте и установите его в приложении DocRadar на ПК или Android.',
                  style: const TextStyle(fontSize: 12, color: _accent),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: releases.isEmpty
                  ? Center(
                      child: Text(
                        _loading ? 'Загрузка релизов…' : 'Релизы ещё не загружены. Нажмите «Обновить», чтобы запросить публичные релизы GitHub — данные сохраняются в кэше на ПК.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 13,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: releases.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) => _releaseCard(releases[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _releaseCard(Map<String, dynamic> r) {
    final assets = [
      for (final raw in (r['assets'] as List? ?? const []))
        (raw as Map).cast<String, dynamic>(),
    ];
    final latest = r['is_latest_manifest'] == true;
    final update = latest && _data?['update_available'] == true;
    final body = (r['body'] ?? '').toString().trim();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: update ? _accent.withValues(alpha: 0.6) : Colors.white12,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                (r['name'] ?? r['tag_name'] ?? '').toString(),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              _tag((r['tag_name'] ?? '').toString(), Colors.white70),
              if (r['is_auto_latest'] == true) _tag('auto-latest', _blue),
              if (r['prerelease'] == true) _tag('pre-release', _amber),
              if (update)
                _tag('Доступно обновление', _accent)
              else if (latest)
                _tag('Актуальный манифест', _accent),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'Опубликовано: ${_date(r['published_at'])}',
            style: const TextStyle(fontSize: 11, color: Colors.white54),
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              body,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.white70,
                height: 1.35,
              ),
            ),
          ],
          if (assets.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final a in assets)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    const Icon(
                      Icons.attachment_rounded,
                      size: 14,
                      color: Colors.white54,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${a['name']} · ${_size(a['size'])}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          _open((a['download_url'] ?? '').toString()),
                      child: const Text(
                        'Открыть',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _open((r['html_url'] ?? '').toString()),
              icon: const Icon(Icons.open_in_new_rounded, size: 15),
              label: const Text(
                'Открыть релиз на GitHub',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    ),
  );
}
