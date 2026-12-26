import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../app/theme.dart';
import '../core/app_version.dart';
import '../core/webauth/web_crypto.dart';
import '../features/remote_access/presentation/web_login_screen.dart';
import 'web_api_client.dart';
import 'web_dom.dart';

const _accent = Color(0xFF14B8A6);
const _red = Color(0xFFDC2626);
const _amber = Color(0xFFD97706);
const _green = Color(0xFF16A34A);
const _blue = Color(0xFF2563EB);

/// DocRadar Web client (W2). Everything sensitive lives in Dart variables in
/// RAM only — there is no localStorage/IndexedDB usage, no cookies and no
/// plaintext download cache. Closing the tab or idle timeout wipes keys and
/// revokes the session.
class DocRadarWebApp extends StatefulWidget {
  const DocRadarWebApp({super.key});

  @override
  State<DocRadarWebApp> createState() => _DocRadarWebAppState();
}

class _DocRadarWebAppState extends State<DocRadarWebApp> {
  bool _isDark = true;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DocRadar Web',
      debugShowCheckedModeBanner: false,
      theme: DocRadarTheme.light(),
      darkTheme: DocRadarTheme.dark(),
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: WebClientHome(
        isDark: _isDark,
        onToggleTheme: () => setState(() => _isDark = !_isDark),
      ),
    );
  }
}

class WebClientHome extends StatefulWidget {
  const WebClientHome({
    super.key,
    this.isDark = true,
    this.onToggleTheme,
  });

  final bool isDark;
  final VoidCallback? onToggleTheme;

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
  List<Map<String, dynamic>> _smartFolders = const [];
  Map<String, dynamic> _stats = const {};
  Map<String, dynamic> _upcomingCosts = const {};
  List<Map<String, dynamic>> _searchResults = const [];
  String _query = '';
  bool _searching = false;
  bool _showDashboard = true;
  String? _selectedFolderId;
  String? _selectedSmartFolderId;
  String? _statusFilter;
  bool _inboxOnly = false;
  final Set<String> _selectedDocIds = {};
  WebServerHealthStatus _serverHealth = WebServerHealthStatus.checking;
  String _serverVersion = '';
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
    _idleTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_unlocked) return;
      final elapsed = DateTime.now().difference(_lastActivity);
      if (elapsed >= Duration(minutes: _idleMinutes)) {
        unawaited(_lock(message: 'Сессия заблокирована по неактивности.'));
      } else if (mounted) {
        setState(() {});
      }
    });
    unawaited(_checkServerHealth());
  }

  Future<void> _checkServerHealth() async {
    if (mounted) setState(() => _serverHealth = WebServerHealthStatus.checking);
    try {
      final h = await _api.health();
      if (!mounted) return;
      final status = (h['status'] ?? '').toString();
      final ready = h['vault_ready'] == true || status == 'ok';
      setState(() {
        _serverVersion = (h['version'] ?? '').toString();
        _serverHealth = ready
            ? WebServerHealthStatus.online
            : WebServerHealthStatus.locked;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _serverHealth = WebServerHealthStatus.offline);
      }
    }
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
        _smartFolders = const [];
        _stats = const {};
        _upcomingCosts = const {};
        _searchResults = const [];
        _query = '';
        _detail = null;
        _detailLoading = false;
        _showDashboard = true;
        _selectedFolderId = null;
        _selectedSmartFolderId = null;
        _statusFilter = null;
        _selectedDocIds.clear();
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
        _smartFolders = [
          for (final raw in (map['smart_folders'] as List? ?? const []))
            (raw as Map).cast<String, dynamic>(),
        ];
        _upcomingCosts = ((map['upcoming_costs'] as Map?) ?? const {})
            .cast<String, dynamic>();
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
    if (_statusFilter != null) {
      return source
          .where((d) => (d['status'] ?? '').toString() == _statusFilter)
          .toList();
    }
    if (_selectedSmartFolderId != null) {
      final sf = _smartFolders
          .where((s) => (s['id'] ?? '').toString() == _selectedSmartFolderId)
          .firstOrNull;
      final allowed = {
        for (final id in (sf?['doc_ids'] as List? ?? const [])) id.toString(),
      };
      return source
          .where((d) => allowed.contains((d['id'] ?? '').toString()))
          .toList();
    }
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

  String _formatCosts(dynamic rawMap) {
    if (rawMap is! Map || rawMap.isEmpty) return '0 ₽';
    final parts = <String>[];
    rawMap.forEach((k, v) {
      if (v is! num || v <= 0) return;
      final code = k.toString().toUpperCase();
      final sym = switch (code) {
        'RUB' => '₽',
        'USD' => r'$',
        'EUR' => '€',
        'KZT' => '₸',
        'CNY' => '¥',
        _ => code,
      };
      final n = v.round().toString().replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'),
        (_) => ' ',
      );
      parts.add('$n $sym');
    });
    return parts.isEmpty ? '0 ₽' : parts.join(' · ');
  }

  int get _idleRemainingSeconds {
    final total = _idleMinutes * 60;
    final elapsed = DateTime.now().difference(_lastActivity).inSeconds;
    final rem = total - elapsed;
    return rem < 0 ? 0 : (rem > total ? total : rem);
  }

  String _formatCountdown(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Widget _highlightedTitle(String text, String query, TextStyle baseStyle) {
    final q = query.trim();
    if (q.isEmpty) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    final lower = text.toLowerCase();
    final qLower = q.toLowerCase();
    final spans = <TextSpan>[];
    var cursor = 0;
    while (cursor < text.length) {
      final idx = lower.indexOf(qLower, cursor);
      if (idx < 0) {
        spans.add(TextSpan(text: text.substring(cursor)));
        break;
      }
      if (idx > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, idx)));
      }
      spans.add(
        TextSpan(
          text: text.substring(idx, idx + q.length),
          style: baseStyle.copyWith(
            backgroundColor: _accent.withValues(alpha: 0.28),
          ),
        ),
      );
      cursor = idx + q.length;
    }
    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Future<void> _openPreviewLightbox(
    List<String> urls,
    int initialIndex,
    String filename,
  ) async {
    if (urls.isEmpty) return;
    var index = initialIndex.clamp(0, urls.length - 1);
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final scheme = Theme.of(ctx).colorScheme;
          return Dialog.fullscreen(
            backgroundColor: scheme.surface,
            child: SafeArea(
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$filename · Стр. ${index + 1} / ${urls.length}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (urls.length > 1) ...[
                          IconButton(
                            tooltip: 'Предыдущая страница',
                            onPressed: index > 0
                                ? () => setModalState(() => index--)
                                : null,
                            icon: const Icon(Icons.chevron_left_rounded),
                          ),
                          IconButton(
                            tooltip: 'Следующая страница',
                            onPressed: index < urls.length - 1
                                ? () => setModalState(() => index++)
                                : null,
                            icon: const Icon(Icons.chevron_right_rounded),
                          ),
                        ],
                        IconButton(
                          tooltip: 'Закрыть просмотр',
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: InteractiveViewer(
                      minScale: 0.5,
                      maxScale: 5.0,
                      child: Center(
                        child: Image.network(
                          urls[index],
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Text(
                            'Не удалось отобразить страницу.',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () {
          if (_unlocked) _searchFocus.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (!_unlocked) return;
          if (_detail != null) {
            _revokeAllPreviews();
            setState(() => _detail = null);
          } else if (_query.isNotEmpty || _search.text.isNotEmpty) {
            _search.clear();
            setState(() {
              _query = '';
              _searchResults = const [];
            });
          }
        },
        const SingleActivator(
          LogicalKeyboardKey.keyL,
          control: true,
          shift: true,
        ): () {
          if (_unlocked) {
            unawaited(_lock(message: 'Экстренная блокировка выполнена.'));
          }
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
                          color: Theme.of(context).colorScheme.surfaceContainerHigh,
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
    return WebLoginScreen(
      pinController: _pin,
      passwordController: _password,
      idleMinutesChoice: _idleMinutesChoice,
      allowedIdleChoices: _allowedIdleChoices,
      onIdleChanged: (v) {
        setState(() {
          _idleMinutesChoice = v;
          _idleChoiceTouched = true;
        });
      },
      busy: _busy,
      error: _error,
      info: _info,
      serverHealth: _serverHealth,
      serverVersion: _serverVersion,
      onRefreshHealth: _checkServerHealth,
      onSubmit: _login,
      isDark: widget.isDark,
      onToggleTheme: widget.onToggleTheme,
    );
  }

  Widget _buildWorkspace() {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 960;
    final sidebar = _buildFolders(
      onNavigate: narrow ? () => Navigator.of(context).maybePop() : null,
    );
    return Scaffold(
      drawer: narrow ? Drawer(child: SafeArea(child: sidebar)) : null,
      appBar: AppBar(
        title: Row(
          children: [
            Icon(Icons.radar_rounded, color: scheme.primary, size: 22),
            const SizedBox(width: 8),
            const Text('DocRadar Web'),
            if (!narrow && (_meta?.deviceName ?? '').isNotEmpty) ...[
              const SizedBox(width: 12),
              Text(
                _meta!.deviceName,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
        actions: [
          if (width >= 520) ...[
            Tooltip(
              message: 'До автоблокировки вкладки (нажмите, чтобы продлить)',
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  _markActivity();
                  setState(() {});
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: (_idleRemainingSeconds <= 60 ? _amber : scheme.primary)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: (_idleRemainingSeconds <= 60
                              ? _amber
                              : scheme.primary)
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.timer_outlined,
                        size: 14,
                        color: _idleRemainingSeconds <= 60
                            ? _amber
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _formatCountdown(_idleRemainingSeconds),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _idleRemainingSeconds <= 60
                              ? _amber
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
          ],
          if (widget.onToggleTheme != null)
            IconButton(
              tooltip: widget.isDark ? 'Светлая тема' : 'Тёмная тема',
              onPressed: widget.onToggleTheme,
              icon: Icon(
                widget.isDark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
                size: 19,
              ),
            ),
          if (!narrow) ...[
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
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickAndUpload,
              icon: const Icon(Icons.upload_file_rounded, size: 17),
              label: const Text('Загрузить'),
            ),
            const SizedBox(width: 6),
          ] else
            IconButton(
              tooltip: 'Загрузить файл',
              onPressed: _busy ? null : _pickAndUpload,
              icon: const Icon(Icons.upload_file_rounded, size: 20),
            ),
          IconButton(
            tooltip: 'Экстренная блокировка (Ctrl+Shift+L)',
            onPressed: () =>
                _lock(message: 'Экстренная блокировка выполнена.'),
            icon: const Icon(Icons.lock_rounded, color: _red, size: 20),
          ),
          const SizedBox(width: 6),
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
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    onSubmitted: (_) {
                      setState(() => _showDashboard = false);
                      _runSearch();
                    },
                    onChanged: (_) {
                      if (_search.text.trim().isEmpty && _query.isNotEmpty) {
                        _runSearch();
                      }
                    },
                    decoration: InputDecoration(
                      hintText: narrow
                          ? 'Поиск по реквизитам и OCR…'
                          : 'Глобальный поиск: реквизиты, теги, папки, OCR-текст (Ctrl+K)',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: IconButton(
                        tooltip: 'Найти',
                        onPressed: () {
                          setState(() => _showDashboard = false);
                          _runSearch();
                        },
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
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Обновить данные',
                  onPressed: _busy ? null : _loadBootstrap,
                  icon: const Icon(Icons.refresh_rounded, size: 19),
                ),
              ],
            ),
          ),
          Expanded(
            child: narrow
                ? ((_detail != null || _detailLoading)
                      ? _buildDetail()
                      : (_showDashboard && _query.isEmpty
                            ? _buildDashboard()
                            : _buildDocumentList()))
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 260, child: sidebar),
                      const VerticalDivider(width: 1),
                      Expanded(
                        child: _showDashboard && _query.isEmpty
                            ? _buildDashboard()
                            : _buildDocumentList(),
                      ),
                      if (_detail != null || _detailLoading) ...[
                        const VerticalDivider(width: 1),
                        SizedBox(width: 430, child: _buildDetail()),
                      ],
                    ],
                  ),
          ),
          if (_selectedDocIds.isNotEmpty) _buildBundleTray(),
        ],
      ),
    );
  }

  Widget _buildDashboard() {
    final scheme = Theme.of(context).colorScheme;
    final overdue = (_stats['overdue'] as num?)?.toInt() ?? 0;
    final critical = (_stats['critical'] as num?)?.toInt() ?? 0;
    final warning = (_stats['warning'] as num?)?.toInt() ?? 0;
    final inProgress = (_stats['in_progress'] as num?)?.toInt() ?? 0;
    final ok = (_stats['ok'] as num?)?.toInt() ?? 0;
    final inbox = (_stats['inbox'] as num?)?.toInt() ?? 0;
    final total = (_stats['total'] as num?)?.toInt() ?? _documents.length;

    final urgent = _documents
        .where((d) => const {'overdue', 'critical', 'warning'}.contains(d['status']))
        .take(8)
        .toList();

    void openFilter(String? status, {bool inboxOnly = false}) {
      setState(() {
        _showDashboard = false;
        _statusFilter = status;
        _inboxOnly = inboxOnly;
        _selectedFolderId = null;
        _selectedSmartFolderId = null;
        _query = '';
        _search.clear();
        _searchResults = const [];
      });
    }

    Widget metricCard(String label, int value, Color color, IconData icon, VoidCallback onTap) {
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 19),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$value',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                    ),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget costChip(String label, dynamic data) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _formatCosts(data),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final barSum = (overdue + critical + warning + inProgress + ok).clamp(1, 1 << 30);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                scheme.primary.withValues(alpha: 0.22),
                scheme.surfaceContainerLowest,
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.primary.withValues(alpha: 0.35)),
          ),
          child: Wrap(
            spacing: 16,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Обзор хранилища',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Всего документов: $total · во входящих: $inbox · в норме: $ok',
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : _pickAndUpload,
                    icon: const Icon(Icons.upload_file_rounded, size: 16),
                    label: const Text('Загрузить файл'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => openFilter(null, inboxOnly: true),
                    icon: const Icon(Icons.inbox_rounded, size: 16),
                    label: Text('Входящие ($inbox)'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _showReleases,
                    icon: const Icon(Icons.new_releases_outlined, size: 16),
                    label: const Text('Релизы'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 760 ? 4 : 2;
            const spacing = 10.0;
            final cardW = (c.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                SizedBox(
                  width: cardW,
                  child: metricCard(
                    'Просрочено',
                    overdue,
                    _red,
                    Icons.error_rounded,
                    () => openFilter('overdue'),
                  ),
                ),
                SizedBox(
                  width: cardW,
                  child: metricCard(
                    'Критично',
                    critical,
                    _amber,
                    Icons.local_fire_department_rounded,
                    () => openFilter('critical'),
                  ),
                ),
                SizedBox(
                  width: cardW,
                  child: metricCard(
                    'Внимание',
                    warning,
                    const Color(0xFFEAB308),
                    Icons.warning_amber_rounded,
                    () => openFilter('warning'),
                  ),
                ),
                SizedBox(
                  width: cardW,
                  child: metricCard(
                    'В работе',
                    inProgress,
                    _blue,
                    Icons.hourglass_top_rounded,
                    () => openFilter('inProgress'),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 10,
            child: Row(
              children: [
                if (overdue > 0)
                  Expanded(
                    flex: (overdue * 100 ~/ barSum).clamp(1, 100),
                    child: Container(color: _red),
                  ),
                if (critical > 0)
                  Expanded(
                    flex: (critical * 100 ~/ barSum).clamp(1, 100),
                    child: Container(color: _amber),
                  ),
                if (warning > 0)
                  Expanded(
                    flex: (warning * 100 ~/ barSum).clamp(1, 100),
                    child: Container(color: const Color(0xFFEAB308)),
                  ),
                if (inProgress > 0)
                  Expanded(
                    flex: (inProgress * 100 ~/ barSum).clamp(1, 100),
                    child: Container(color: _blue),
                  ),
                Expanded(
                  flex: (ok * 100 ~/ barSum).clamp(1, 100),
                  child: Container(color: _green),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Предстоящие расходы',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            costChip('30 дней', _upcomingCosts['days_30']),
            const SizedBox(width: 8),
            costChip('90 дней', _upcomingCosts['days_90']),
            const SizedBox(width: 8),
            costChip('12 месяцев', _upcomingCosts['days_365']),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Горящие сроки',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
            TextButton(
              onPressed: () => openFilter(null),
              child: const Text('Все документы'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (urgent.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text('Срочных документов сейчас нет — всё под контролем.'),
          )
        else
          for (final d in urgent)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                tileColor: scheme.surfaceContainerLowest,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.65),
                  ),
                ),
                leading: Container(
                  width: 8,
                  height: 36,
                  decoration: BoxDecoration(
                    color: _statusColor((d['status'] ?? '').toString()),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                title: Text(
                  (d['title'] ?? '').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  [
                    (d['doc_type_title'] ?? '').toString(),
                    if ((d['doc_number'] ?? '').toString().isNotEmpty)
                      '№ ${d['doc_number']}',
                    'срок ${_docDate(d['due_date'])}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _openDocument((d['id'] ?? '').toString()),
              ),
            ),
      ],
    );
  }

  Widget _buildBundleTray() {
    final scheme = Theme.of(context).colorScheme;
    final ids = _selectedDocIds.toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        border: Border(
          top: BorderSide(color: scheme.primary.withValues(alpha: 0.45)),
        ),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Выбрано для пакета: ${ids.length}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _export(ids, 'pdf'),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                label: const Text('Единый PDF'),
              ),
              FilledButton.icon(
                onPressed: _busy ? null : () => _export(ids, 'zip'),
                icon: const Icon(Icons.archive_outlined, size: 16),
                label: const Text('ZIP-архив'),
              ),
              TextButton(
                onPressed: () => setState(() => _selectedDocIds.clear()),
                child: const Text('Снять'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFolders({VoidCallback? onNavigate}) {
    final scheme = Theme.of(context).colorScheme;
    final roots = _folders
        .where((f) => (f['parent_id'] ?? '').toString().isEmpty)
        .toList();
    Widget tile({
      required String label,
      required IconData icon,
      required bool selected,
      required VoidCallback onTap,
      String? trailing,
      int depth = 0,
    }) => Padding(
      padding: EdgeInsets.only(left: depth * 12.0, top: 2, bottom: 2),
      child: ListTile(
        dense: true,
        selected: selected,
        selectedTileColor: scheme.primary.withValues(alpha: 0.14),
        leading: Icon(icon, size: 18),
        title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: trailing == null
            ? null
            : Text(
                trailing,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
        onTap: () {
          onTap();
          onNavigate?.call();
        },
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
          selected:
              !_showDashboard &&
              _selectedFolderId == id &&
              _selectedSmartFolderId == null &&
              !_inboxOnly,
          depth: depth,
          onTap: () {
            setState(() {
              _showDashboard = false;
              _selectedFolderId = id;
              _selectedSmartFolderId = null;
              _statusFilter = null;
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
          label: 'Обзор',
          icon: Icons.space_dashboard_outlined,
          selected: _showDashboard && _query.isEmpty,
          onTap: () => setState(() {
            _showDashboard = true;
            _selectedFolderId = null;
            _selectedSmartFolderId = null;
            _statusFilter = null;
            _inboxOnly = false;
            _query = '';
            _search.clear();
            _searchResults = const [];
          }),
        ),
        tile(
          label: 'Все документы',
          icon: Icons.all_inbox_rounded,
          selected:
              !_showDashboard &&
              _selectedFolderId == null &&
              _selectedSmartFolderId == null &&
              _statusFilter == null &&
              !_inboxOnly &&
              _query.isEmpty,
          trailing: '${_stats['total'] ?? _documents.length}',
          onTap: () => setState(() {
            _showDashboard = false;
            _selectedFolderId = null;
            _selectedSmartFolderId = null;
            _statusFilter = null;
            _inboxOnly = false;
            _query = '';
            _search.clear();
            _searchResults = const [];
          }),
        ),
        tile(
          label: 'Inbox',
          icon: Icons.inbox_rounded,
          selected: !_showDashboard && _inboxOnly,
          trailing: '${_stats['inbox'] ?? 0}',
          onTap: () => setState(() {
            _showDashboard = false;
            _inboxOnly = true;
            _selectedFolderId = null;
            _selectedSmartFolderId = null;
            _statusFilter = null;
            _query = '';
            _search.clear();
            _searchResults = const [];
          }),
        ),
        if (_smartFolders.isNotEmpty) ...[
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            child: Text(
              'УМНЫЕ ПАПКИ',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 1.2,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final sf in _smartFolders)
            tile(
              label: (sf['name'] ?? '').toString(),
              icon: Icons.auto_awesome_outlined,
              selected:
                  !_showDashboard &&
                  _selectedSmartFolderId == (sf['id'] ?? '').toString(),
              trailing: '${sf['count'] ?? 0}',
              onTap: () => setState(() {
                _showDashboard = false;
                _selectedSmartFolderId = (sf['id'] ?? '').toString();
                _selectedFolderId = null;
                _statusFilter = null;
                _inboxOnly = false;
                _query = '';
                _search.clear();
                _searchResults = const [];
              }),
            ),
        ],
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'АРХИВ',
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.2,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Создать папку',
                visualDensity: VisualDensity.compact,
                iconSize: 17,
                onPressed: () =>
                    _showCreateFolderDialog(parentId: _selectedFolderId),
                icon: const Icon(Icons.create_new_folder_outlined),
              ),
            ],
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
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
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
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _statChip('Всего', '${_stats['total'] ?? docs.length}', _blue),
                _statChip('Просрочено', '${_stats['overdue'] ?? 0}', _red),
                _statChip('Срочно', '${_stats['critical'] ?? 0}', _amber),
                _statChip('Скоро срок', '${_stats['warning'] ?? 0}', _green),
                FilledButton.tonalIcon(
                  onPressed: () => _showUpsertDocumentDialog(),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Документ'),
                ),
                Text(
                  _query.isNotEmpty
                      ? 'Поиск: «$_query» · найдено ${docs.length}'
                      : 'Документов: ${docs.length}',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: docs.isEmpty
              ? Center(
                  child: Text(
                    _query.isNotEmpty
                        ? 'Ничего не найдено.'
                        : 'Нет документов для отображения.',
                    style: TextStyle(color: muted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final d = docs[i];
                    final docId = (d['id'] ?? '').toString();
                    final status = (d['status'] ?? '').toString();
                    final selected = _selectedDocIds.contains(docId);
                    return ListTile(
                      tileColor: Theme.of(context).colorScheme.surfaceContainerLowest,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
                        ),
                      ),
                      leading: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: selected,
                            visualDensity: VisualDensity.compact,
                            onChanged: (v) {
                              setState(() {
                                if (v == true) {
                                  _selectedDocIds.add(docId);
                                } else {
                                  _selectedDocIds.remove(docId);
                                }
                              });
                            },
                          ),
                          Container(
                            width: 6,
                            height: 36,
                            decoration: BoxDecoration(
                              color: _statusColor(status),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: _highlightedTitle(
                              (d['title'] ?? '').toString(),
                              _query,
                              const TextStyle(fontWeight: FontWeight.w700),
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
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            [
                              (d['doc_type_title'] ?? '').toString(),
                              if ((d['doc_number'] ?? '').toString().isNotEmpty)
                                '№ ${d['doc_number']}',
                              if ((d['folder_name'] ?? '').toString().isNotEmpty)
                                'Папка: ${d['folder_name']}',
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
                          if ((d['snippet'] ?? '').toString().trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: _snippetHighlight(
                                d['snippet'].toString(),
                                TextStyle(fontSize: 11.5, color: muted),
                              ),
                            ),
                        ],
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
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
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
            style: TextStyle(fontSize: 12, color: muted),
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
            style: TextStyle(color: muted, height: 1.4),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if ((d['requisites_line'] ?? '').toString().trim().isNotEmpty)
              OutlinedButton.icon(
                onPressed: () async {
                  await WebDom.copyText(d['requisites_line'].toString());
                  if (mounted) {
                    setState(() => _info = 'Реквизиты скопированы.');
                  }
                },
                icon: const Icon(Icons.copy_all_rounded, size: 15),
                label: const Text('Копировать реквизиты'),
              ),
            OutlinedButton.icon(
              onPressed: () => _showUpsertDocumentDialog(existing: d),
              icon: const Icon(Icons.edit_outlined, size: 15),
              label: const Text('Редактировать'),
            ),
            OutlinedButton.icon(
              onPressed: () => _showMoveDocumentDialog(d),
              icon: const Icon(Icons.drive_file_move_outlined, size: 15),
              label: const Text('В папку'),
            ),
            OutlinedButton.icon(
              onPressed: () => _showExportDialog([(d['id'] ?? '').toString()]),
              icon: const Icon(Icons.archive_outlined, size: 15),
              label: const Text('Экспорт'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          'Документы и ЭЦП',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        if (attachments.isEmpty)
          Text('Вложений нет.', style: TextStyle(color: muted)),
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
                color: a['status'] == 'done' ? _green : muted,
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
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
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
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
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
                color: isSig ? _accent : muted,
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
            style: TextStyle(fontSize: 11, color: muted),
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
              for (var pageIdx = 0; pageIdx < urls.length; pageIdx++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _openPreviewLightbox(
                      urls,
                      pageIdx,
                      (att['filename'] ?? 'Документ').toString(),
                    ),
                    child: Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            urls[pageIdx],
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => Text(
                              'Не удалось отобразить страницу.',
                              style: TextStyle(color: muted),
                            ),
                          ),
                        ),
                        Container(
                          margin: const EdgeInsets.all(6),
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Icon(
                            Icons.zoom_in_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                      ],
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

  Widget _snippetHighlight(String snippet, TextStyle baseStyle) {
    final spans = <TextSpan>[];
    var cursor = 0;
    while (cursor < snippet.length) {
      final start = snippet.indexOf('[[', cursor);
      if (start < 0) {
        spans.add(TextSpan(text: snippet.substring(cursor)));
        break;
      }
      if (start > cursor) {
        spans.add(TextSpan(text: snippet.substring(cursor, start)));
      }
      final end = snippet.indexOf(']]', start + 2);
      if (end < 0) {
        spans.add(TextSpan(text: snippet.substring(start)));
        break;
      }
      spans.add(
        TextSpan(
          text: snippet.substring(start + 2, end),
          style: baseStyle.copyWith(
            fontWeight: FontWeight.w700,
            backgroundColor: _accent.withValues(alpha: 0.25),
          ),
        ),
      );
      cursor = end + 2;
    }
    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  Future<void> _showCreateFolderDialog({String? parentId}) async {
    final webKey = _webKey;
    final token = _token;
    if (webKey == null || token == null) return;
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая папка архива'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Название папки'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Создать'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await _api.createFolder(
        name: name,
        parentId: parentId,
        webKey: webKey,
        token: token,
      );
      await _loadBootstrap();
      if (mounted) {
        setState(() => _info = 'Папка «$name» создана.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Ошибка создания папки: $e');
    }
  }

  Future<void> _showMoveDocumentDialog(Map<String, dynamic> doc) async {
    final webKey = _webKey;
    final token = _token;
    if (webKey == null || token == null) return;
    final docId = (doc['id'] ?? '').toString();
    if (docId.isEmpty) return;
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Переместить в папку'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, '__root__'),
            child: const Text('Без папки (корень)'),
          ),
          for (final f in _folders)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, (f['id'] ?? '').toString()),
              child: Text((f['name'] ?? '').toString()),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    try {
      await _api.moveDocument(
        documentId: docId,
        folderId: chosen == '__root__' ? null : chosen,
        webKey: webKey,
        token: token,
      );
      await _loadBootstrap();
      if (mounted) {
        setState(() => _info = 'Документ перемещён.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Не удалось переместить: $e');
    }
  }

  Future<void> _showUpsertDocumentDialog({Map<String, dynamic>? existing}) async {
    final webKey = _webKey;
    final token = _token;
    if (webKey == null || token == null) return;
    final titleCtrl = TextEditingController(
      text: (existing?['title'] ?? '').toString(),
    );
    final numberCtrl = TextEditingController(
      text: (existing?['doc_number'] ?? '').toString(),
    );
    final issuerCtrl = TextEditingController(
      text: (existing?['issuer'] ?? '').toString(),
    );
    final notesCtrl = TextEditingController(
      text: (existing?['notes'] ?? '').toString(),
    );
    var docType = (existing?['doc_type'] ?? 'standard').toString();
    var folderId =
        existing?['folder_id']?.toString() ?? _selectedFolderId ?? '';
    final dueRaw = existing?['due_date'];
    var dueDate = dueRaw is num
        ? DateTime.fromMillisecondsSinceEpoch(dueRaw.toInt())
        : null;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(
            existing == null ? 'Новый документ' : 'Редактировать документ',
          ),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: titleCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Название документа *',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: const [
                      'standard',
                      'prescription',
                      'correspondence',
                      'contract',
                      'recurring',
                    ].contains(docType)
                        ? docType
                        : 'standard',
                    decoration: const InputDecoration(labelText: 'Тип'),
                    items: const [
                      DropdownMenuItem(
                        value: 'standard',
                        child: Text('Документ'),
                      ),
                      DropdownMenuItem(
                        value: 'prescription',
                        child: Text('Предписание'),
                      ),
                      DropdownMenuItem(
                        value: 'correspondence',
                        child: Text('Письмо'),
                      ),
                      DropdownMenuItem(
                        value: 'contract',
                        child: Text('Договор'),
                      ),
                      DropdownMenuItem(
                        value: 'recurring',
                        child: Text('Регламент'),
                      ),
                    ],
                    onChanged: (v) =>
                        setLocal(() => docType = v ?? 'standard'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: numberCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Номер',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: issuerCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Орган / контрагент',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: _folders.any(
                      (f) => (f['id'] ?? '').toString() == folderId,
                    )
                        ? folderId
                        : '',
                    decoration: const InputDecoration(labelText: 'Папка'),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Без папки (Inbox)'),
                      ),
                      for (final f in _folders)
                        DropdownMenuItem(
                          value: (f['id'] ?? '').toString(),
                          child: Text((f['name'] ?? '').toString()),
                        ),
                    ],
                    onChanged: (v) => setLocal(() => folderId = v ?? ''),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          dueDate == null
                              ? 'Срок: не указан'
                              : 'Срок: ${dueDate!.day.toString().padLeft(2, '0')}.${dueDate!.month.toString().padLeft(2, '0')}.${dueDate!.year}',
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                            initialDate: dueDate ?? DateTime.now(),
                          );
                          if (picked != null) {
                            setLocal(() => dueDate = picked);
                          }
                        },
                        child: const Text('Выбрать дату'),
                      ),
                      if (dueDate != null)
                        IconButton(
                          tooltip: 'Сбросить дату',
                          onPressed: () => setLocal(() => dueDate = null),
                          icon: const Icon(Icons.clear_rounded, size: 18),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: notesCtrl,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(labelText: 'Примечание'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: Text(existing == null ? 'Создать' : 'Сохранить'),
            ),
          ],
        ),
      ),
    );

    final title = titleCtrl.text.trim();
    final number = numberCtrl.text.trim();
    final issuer = issuerCtrl.text.trim();
    final notes = notesCtrl.text.trim();
    titleCtrl.dispose();
    numberCtrl.dispose();
    issuerCtrl.dispose();
    notesCtrl.dispose();

    if (saved != true || title.isEmpty || !mounted) return;
    try {
      final result = await _api.upsertDocument(
        id: existing?['id']?.toString(),
        title: title,
        docType: docType,
        docNumber: number,
        issuer: issuer,
        notes: notes,
        folderId: folderId.isEmpty ? null : folderId,
        dueDateMs: dueDate?.millisecondsSinceEpoch,
        webKey: webKey,
        token: token,
      );
      await _loadBootstrap();
      final docId = (result['id'] ?? existing?['id'] ?? '').toString();
      if (existing != null && docId.isNotEmpty) {
        await _openDocument(docId);
      }
      if (mounted) {
        setState(
          () => _info = existing == null
              ? 'Документ «$title» создан.'
              : 'Документ «$title» обновлён.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Не удалось сохранить документ: $e');
      }
    }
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
    final rawVer = (data?['current_version'] ?? '').toString().trim();
    final currentVersion = rawVer.isEmpty ? appVersionName : rawVer;
    final rawBuild = data?['current_build'];
    final currentBuild =
        (rawBuild is int && rawBuild > 0) ? rawBuild : appVersionCode;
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
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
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
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ] else if (fetchedAt != null) ...[
              const SizedBox(height: 6),
              Text(
                'Обновлено: ${_date(fetchedAt)}',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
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
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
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
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: update
              ? _accent.withValues(alpha: 0.6)
              : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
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
              _tag((r['tag_name'] ?? '').toString(), muted),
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
            style: TextStyle(fontSize: 11, color: muted),
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              body,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: muted,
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
                    Icon(
                      Icons.attachment_rounded,
                      size: 14,
                      color: muted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${a['name']} · ${_size(a['size'])}',
                        style: TextStyle(
                          fontSize: 12,
                          color: muted,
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
