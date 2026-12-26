import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;

import '../../../features/archive/domain/routing_decision.dart';

/// Optional AI-assisted document sorting configuration.
///
/// Modes:
/// - `off`: strictly offline pure-Dart rules + taxonomy + TF-IDF (default).
/// - `local`: local inference server only (Ollama / LM Studio / llama.cpp on
///   loopback or private RFC1918 LAN IPs). Public internet URLs are rejected.
/// - `custom_api`: user-provided OpenAI-compatible HTTPS API endpoint (API key
///   lives strictly in platform secure storage, never in `settings.json`).
class AiRoutingConfig {
  const AiRoutingConfig({
    this.mode = 'off',
    this.localPreset = 'ollama',
    this.baseUrl = 'http://127.0.0.1:11434',
    this.model = '',
    this.apiKey = '',
    this.timeoutSeconds = 20,
    this.redactPii = true,
    this.onlyFallback = true,
  });

  final String mode; // off | local | custom_api
  final String localPreset; // ollama | lm_studio | llama_cpp | custom_local
  final String baseUrl;
  final String model;
  final String apiKey;
  final int timeoutSeconds;
  final bool redactPii;
  final bool onlyFallback;

  bool get isEnabled => mode == 'local' || mode == 'custom_api';
  bool get isLocal => mode == 'local';
  bool get isOllama =>
      isLocal && localPreset == 'ollama' && !baseUrl.trim().endsWith('/v1');

  static String defaultBaseUrlForPreset(String preset) => switch (preset) {
    'lm_studio' => 'http://127.0.0.1:1234/v1',
    'llama_cpp' => 'http://127.0.0.1:8080/v1',
    'ollama' => 'http://127.0.0.1:11434',
    _ => 'http://127.0.0.1:11434',
  };

  AiRoutingConfig copyWith({
    String? mode,
    String? localPreset,
    String? baseUrl,
    String? model,
    String? apiKey,
    int? timeoutSeconds,
    bool? redactPii,
    bool? onlyFallback,
  }) => AiRoutingConfig(
    mode: mode ?? this.mode,
    localPreset: localPreset ?? this.localPreset,
    baseUrl: baseUrl ?? this.baseUrl,
    model: model ?? this.model,
    apiKey: apiKey ?? this.apiKey,
    timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
    redactPii: redactPii ?? this.redactPii,
    onlyFallback: onlyFallback ?? this.onlyFallback,
  );
}

class AiFolderOption {
  const AiFolderOption({
    required this.id,
    required this.path,
    this.description = '',
  });
  final String id;
  final String path;
  final String description;
}

class AiConnectionStatus {
  const AiConnectionStatus({
    required this.ok,
    required this.message,
    this.latencyMs = 0,
    this.models = const [],
  });
  final bool ok;
  final String message;
  final int latencyMs;
  final List<String> models;
}

/// Masks common Russian PII (INN, SNILS, passport, bank/card numbers, phone,
/// email) before text leaves DocRadar to a local or remote AI model.
class AiPiiRedactor {
  const AiPiiRedactor._();

  static final RegExp _email = RegExp(
    r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}',
  );
  static final RegExp _snils = RegExp(r'\b\d{3}-\d{3}-\d{3}\s\d{2}\b');
  static final RegExp _passportLabeled = RegExp(
    r'(паспорт[^\d]{0,18})\d{2}\s?\d{2}\s?\d{6}',
    caseSensitive: false,
  );
  static final RegExp _passportGeneric = RegExp(r'\b\d{2}\s\d{2}\s\d{6}\b');
  static final RegExp _innLabeled = RegExp(
    r'(инн[^\d]{0,10})\d{10,12}\b',
    caseSensitive: false,
  );
  static final RegExp _accountOrCard = RegExp(r'\b\d{16,20}\b');
  static final RegExp _phone = RegExp(
    r'(?<!\d)(?:\+7|8)[\s\-\(]*\d{3}[\s\-\)]*\d{3}[\s\-]*\d{2}[\s\-]*\d{2}(?!\d)',
  );

  static String redact(String raw) {
    if (raw.isEmpty) return raw;
    var out = raw;
    out = out.replaceAll(_email, '[СКРЫТО_EMAIL]');
    out = out.replaceAll(_snils, '[СКРЫТО_СНИЛС]');
    out = out.replaceAllMapped(
      _passportLabeled,
      (m) => '${m.group(1)}[СКРЫТО_ПАСПОРТ]',
    );
    out = out.replaceAll(_passportGeneric, '[СКРЫТО_ПАСПОРТ]');
    out = out.replaceAllMapped(_innLabeled, (m) => '${m.group(1)}[СКРЫТО_ИНН]');
    out = out.replaceAll(_accountOrCard, '[СКРЫТО_СЧЁТ]');
    out = out.replaceAll(_phone, '[СКРЫТО_ТЕЛ]');
    return out;
  }
}

typedef AiHttpPost = Future<({int status, String body})> Function(
  Uri uri,
  Map<String, String> headers,
  String body,
  Duration timeout,
);

typedef AiHttpGet = Future<({int status, String body})> Function(
  Uri uri,
  Map<String, String> headers,
  Duration timeout,
);

/// Optional Local AI (Ollama / LM Studio / llama.cpp) and Custom HTTPS AI API
/// classifier used as Level 4 behind offline Rules + Taxonomy + TF-IDF.
class AiDocumentRouter {
  AiDocumentRouter({
    AiHttpPost? httpPost,
    AiHttpGet? httpGet,
  }) : _post = httpPost ?? _defaultPost,
       _get = httpGet ?? _defaultGet;

  final AiHttpPost _post;
  final AiHttpGet _get;

  // Bounded in-memory LRU cache to avoid repeating identical AI requests across
  // Dry Run previews. Keyed by SHA-256 of prompt inputs + folder set hash.
  static const int _maxCacheEntries = 500;
  final Map<String, RoutingDecision?> _cache = {};

  void clearCache() => _cache.clear();

  RoutingDecision? _cacheGet(String key) {
    if (!_cache.containsKey(key)) return null;
    final value = _cache.remove(key);
    _cache[key] = value;
    return value;
  }

  void _cachePut(String key, RoutingDecision? value) {
    _cache.remove(key);
    _cache[key] = value;
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  /// Validates endpoint safety rules:
  /// - `local` permits ONLY loopback / RFC1918 private LAN addresses.
  /// - `custom_api` requires HTTPS (or loopback HTTP for local proxies).
  static String? validateEndpoint(AiRoutingConfig config) {
    if (!config.isEnabled) return 'ИИ-сортировка выключена.';
    final raw = config.baseUrl.trim();
    if (raw.isEmpty) return 'Укажите адрес сервера ИИ.';
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) {
      return 'Некорректный адрес сервера ИИ.';
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return 'Поддерживаются только протоколы http:// и https://.';
    }
    if (config.isLocal) {
      if (!_isLoopbackOrPrivateHost(uri.host)) {
        return 'В режиме «Локальный ИИ» разрешены только локальные адреса (127.0.0.1, localhost, LAN).';
      }
      return null;
    }
    // custom_api
    if (uri.scheme != 'https' && !_isLoopbackHost(uri.host)) {
      return 'Для внешнего ИИ API обязателен защищённый протокол HTTPS.';
    }
    return null;
  }

  static bool _isLoopbackHost(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || h == '127.0.0.1' || h == '::1') return true;
    final addr = InternetAddress.tryParse(h);
    return addr != null && addr.isLoopback;
  }

  static bool _isLoopbackOrPrivateHost(String host) {
    if (_isLoopbackHost(host)) return true;
    final addr = InternetAddress.tryParse(host);
    if (addr == null || addr.type != InternetAddressType.IPv4) return false;
    final b = addr.rawAddress;
    if (b[0] == 10) return true;
    if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
    if (b[0] == 192 && b[1] == 168) return true;
    return false;
  }

  static String _trimBase(String raw) => raw.trim().replaceFirst(RegExp(r'/+$'), '');

  Map<String, String> _headers(AiRoutingConfig config) => {
    'content-type': 'application/json; charset=utf-8',
    'accept': 'application/json',
    if (config.apiKey.trim().isNotEmpty)
      'authorization': 'Bearer ${config.apiKey.trim()}',
  };

  /// Lists available models from Ollama (`/api/tags`) or OpenAI-compatible
  /// (`/v1/models` or `/models`) endpoints.
  Future<List<String>> listModels(AiRoutingConfig config) async {
    final err = validateEndpoint(config);
    if (err != null) throw StateError(err);
    final base = _trimBase(config.baseUrl);
    final timeout = Duration(seconds: config.timeoutSeconds.clamp(5, 90));
    final uri = config.isOllama
        ? Uri.parse('$base/api/tags')
        : Uri.parse(base.endsWith('/v1') ? '$base/models' : '$base/v1/models');
    final resp = await _get(uri, _headers(config), timeout);
    if (resp.status < 200 || resp.status >= 300) {
      throw StateError('Сервер ИИ вернул HTTP ${resp.status}.');
    }
    final decoded = jsonDecode(resp.body);
    final models = <String>{};
    if (decoded is Map) {
      final ollamaModels = decoded['models'];
      if (ollamaModels is List) {
        for (final m in ollamaModels) {
          if (m is Map && m['name'] != null) {
            final name = m['name'].toString().trim();
            if (name.isNotEmpty) models.add(name);
          }
        }
      }
      final openAiModels = decoded['data'];
      if (openAiModels is List) {
        for (final m in openAiModels) {
          if (m is Map && m['id'] != null) {
            final id = m['id'].toString().trim();
            if (id.isNotEmpty) models.add(id);
          }
        }
      }
    }
    final sorted = models.toList()..sort();
    return sorted;
  }

  /// Recommended compact local models for Russian document sorting & Vision-OCR.
  static const List<({String id, String label})> recommendedLocalModels = [
    (id: 'qwen2.5:3b', label: 'Qwen 2.5 3B (быстрая, RU)'),
    (id: 'qwen2.5:7b', label: 'Qwen 2.5 7B (лучшее качество RU)'),
    (id: 'qwen2.5vl:7b', label: 'Qwen 2.5 VL 7B (Vision-OCR)'),
  ];

  /// Downloads a model into a local Ollama server via `POST /api/pull`.
  /// Loopback/RFC1918 validation is enforced strictly.
  Future<({bool ok, String message})> pullOllamaModel(
    AiRoutingConfig config,
    String model,
  ) async {
    final targetModel = model.trim();
    if (targetModel.isEmpty) {
      return (ok: false, message: 'Укажите имя модели Ollama.');
    }
    if (!config.isLocal) {
      return (
        ok: false,
        message: 'Скачивание моделей доступно только в режиме «Локальный ИИ».',
      );
    }
    final err = validateEndpoint(config);
    if (err != null) return (ok: false, message: err);
    final base = _trimBase(config.baseUrl);
    try {
      final resp = await _post(
        Uri.parse('$base/api/pull'),
        _headers(config),
        jsonEncode({'name': targetModel, 'stream': false}),
        const Duration(minutes: 10),
      );
      if (resp.status >= 200 && resp.status < 300) {
        return (
          ok: true,
          message: 'Модель «$targetModel» загружена в Ollama.',
        );
      }
      return (
        ok: false,
        message: 'Ollama вернул HTTP ${resp.status} при загрузке «$targetModel».',
      );
    } catch (e) {
      return (ok: false, message: 'Не удалось скачать «$targetModel»: $e');
    }
  }

  /// Local AI Vault Q&A (offline RAG) with PII redaction and strict citation
  /// filtering against the provided context document IDs.
  Future<({String answer, List<String> citedIds})?> askDocuments({
    required AiRoutingConfig config,
    required String question,
    required List<({String id, String title, String snippet})> contexts,
  }) async {
    final q = question.trim();
    if (!config.isEnabled || q.isEmpty || contexts.isEmpty) return null;
    if (validateEndpoint(config) != null) return null;
    final model = config.model.trim();
    if (model.isEmpty) return null;

    String maybeRedact(String s) =>
        config.redactPii ? AiPiiRedactor.redact(s) : s;

    final limited = contexts.take(12).toList();
    final ctxLines = [
      for (final c in limited)
        '[ID:${c.id}] ${maybeRedact(c.title)}\n${maybeRedact(c.snippet.length > 900 ? c.snippet.substring(0, 900) : c.snippet)}',
    ].join('\n\n---\n\n');

    final systemPrompt =
        'Ты локальный аналитик документов DocRadar. Отвечай ТОЛЬКО на основе '
        'переданных фрагментов документов на русском языке. Если ответа нет в '
        'тексте — честно скажи об этом. Ответь ТОЛЬКО валидным JSON: '
        '{"answer":"...","cited_ids":["id1","id2"]}';
    final userPrompt = 'Документы:\n$ctxLines\n\nВопрос: ${maybeRedact(q)}';

    final base = _trimBase(config.baseUrl);
    final timeout = Duration(seconds: config.timeoutSeconds.clamp(10, 120));
    try {
      final uri = config.isOllama
          ? Uri.parse('$base/api/chat')
          : Uri.parse(
              base.endsWith('/v1')
                  ? '$base/chat/completions'
                  : '$base/v1/chat/completions',
            );
      final payload = config.isOllama
          ? jsonEncode({
              'model': model,
              'stream': false,
              'format': 'json',
              'options': {'temperature': 0.15},
              'messages': [
                {'role': 'system', 'content': systemPrompt},
                {'role': 'user', 'content': userPrompt},
              ],
            })
          : jsonEncode({
              'model': model,
              'temperature': 0.15,
              'response_format': {'type': 'json_object'},
              'messages': [
                {'role': 'system', 'content': systemPrompt},
                {'role': 'user', 'content': userPrompt},
              ],
            });
      final resp = await _post(uri, _headers(config), payload, timeout);
      if (resp.status < 200 || resp.status >= 300) return null;
      final content = _extractContent(jsonDecode(resp.body));
      if (content == null || content.trim().isEmpty) return null;
      final json = _extractJsonObject(content);
      if (json == null) return null;
      final answer = (json['answer'] ?? '').toString().trim();
      if (answer.isEmpty) return null;
      final allowed = {for (final c in limited) c.id};
      final cited = <String>[];
      final rawCited = json['cited_ids'];
      if (rawCited is List) {
        for (final id in rawCited) {
          final s = id.toString().trim();
          if (allowed.contains(s) && !cited.contains(s)) cited.add(s);
        }
      }
      return (answer: answer, citedIds: cited);
    } catch (_) {
      return null;
    }
  }

  /// Tests connectivity and returns latency + discovered model names.
  Future<AiConnectionStatus> testConnection(AiRoutingConfig config) async {
    final err = validateEndpoint(config);
    if (err != null) return AiConnectionStatus(ok: false, message: err);
    final sw = Stopwatch()..start();
    try {
      final models = await listModels(config);
      sw.stop();
      final chosen = config.model.trim();
      final hasChosen = chosen.isEmpty || models.contains(chosen);
      final msg = models.isEmpty
          ? 'Подключение успешно (${sw.elapsedMilliseconds} мс). Список моделей пуст — укажите имя модели вручную.'
          : hasChosen
          ? 'Подключение успешно (${sw.elapsedMilliseconds} мс) · моделей: ${models.length}.'
          : 'Сервер доступен (${sw.elapsedMilliseconds} мс), но модель «$chosen» не найдена в списке (${models.take(3).join(', ')}).';
      return AiConnectionStatus(
        ok: true,
        message: msg,
        latencyMs: sw.elapsedMilliseconds,
        models: models,
      );
    } catch (e) {
      sw.stop();
      return AiConnectionStatus(
        ok: false,
        message: 'Не удалось подключиться к серверу ИИ: $e',
        latencyMs: sw.elapsedMilliseconds,
      );
    }
  }

  /// Classifies a single document against [folders]. Returns `null` on any
  /// network/timeout/parse failure so callers gracefully fall back offline.
  Future<RoutingDecision?> classify({
    required AiRoutingConfig config,
    required String documentId,
    required String title,
    required String issuer,
    required String docType,
    required String filename,
    required String ocrText,
    required List<AiFolderOption> folders,
  }) async {
    if (!config.isEnabled || folders.isEmpty) return null;
    if (validateEndpoint(config) != null) return null;
    final model = config.model.trim();
    if (model.isEmpty) return null;

    String maybeRedact(String s) =>
        config.redactPii ? AiPiiRedactor.redact(s) : s;

    final safeOcr = maybeRedact(ocrText);
    final truncatedOcr = safeOcr.length > 3000
        ? safeOcr.substring(0, 3000)
        : safeOcr;
    final limitedFolders = folders.take(80).toList();
    final folderLines = [
      for (final f in limitedFolders)
        f.description.trim().isNotEmpty
            ? '- id="${f.id}" | path="${f.path}" | desc="${f.description.trim()}"'
            : '- id="${f.id}" | path="${f.path}"',
    ].join('\n');

    final cacheKey = sha256
        .convert(
          utf8.encode(
            '${config.mode}|${config.baseUrl}|$model|$title|$issuer|$docType|'
            '$truncatedOcr|$folderLines',
          ),
        )
        .toString();
    final cached = _cacheGet(cacheKey);
    if (cached != null) {
      return RoutingDecision(
        documentId: documentId,
        targetFolderId: cached.targetFolderId,
        resolvedPath: cached.resolvedPath,
        confidence: cached.confidence,
        source: cached.source,
        reason: cached.reason,
        autoActions: cached.autoActions,
      );
    }

    final systemPrompt =
        'Ты точный ассистент сортировки документов в локальном архиве DocRadar. '
        'Выбери наиболее подходящую папку СТРОГО из переданного списка. '
        'Ответь ТОЛЬКО валидным JSON без markdown-блоков: '
        '{"folder_id":"<id или null>","confidence":0.0..0.92,"reason":"кратко на русском","tags":["опционально"],"doc_type":"standard|prescription|correspondence|contract|recurring|null"}';
    final userPrompt =
        'Папки архива:\n$folderLines\n\n'
        'Документ:\n'
        'Заголовок: ${maybeRedact(title)}\n'
        'Файл: ${maybeRedact(filename)}\n'
        'Орган/отправитель: ${maybeRedact(issuer)}\n'
        'Текущий тип: $docType\n'
        'OCR-текст (фрагмент):\n$truncatedOcr';

    final base = _trimBase(config.baseUrl);
    final timeout = Duration(seconds: config.timeoutSeconds.clamp(5, 90));
    try {
      final Uri uri;
      final String payload;
      if (config.isOllama) {
        uri = Uri.parse('$base/api/chat');
        payload = jsonEncode({
          'model': model,
          'stream': false,
          'format': 'json',
          'options': {'temperature': 0.1},
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
        });
      } else {
        uri = Uri.parse(
          base.endsWith('/v1')
              ? '$base/chat/completions'
              : '$base/v1/chat/completions',
        );
        payload = jsonEncode({
          'model': model,
          'temperature': 0.1,
          'response_format': {'type': 'json_object'},
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
        });
      }

      final resp = await _post(uri, _headers(config), payload, timeout);
      if (resp.status < 200 || resp.status >= 300) return null;
      final parsedOuter = jsonDecode(resp.body);
      final content = _extractContent(parsedOuter);
      if (content == null || content.trim().isEmpty) return null;
      final decisionJson = _extractJsonObject(content);
      if (decisionJson == null) return null;

      final allowed = {for (final f in limitedFolders) f.id: f.path};
      final rawId = decisionJson['folder_id']?.toString().trim() ?? '';
      String? targetId = allowed.containsKey(rawId) ? rawId : null;
      if (targetId == null) {
        final rawPath = (decisionJson['path'] ?? '').toString().trim().toLowerCase();
        if (rawPath.isNotEmpty) {
          for (final f in limitedFolders) {
            if (f.path.toLowerCase() == rawPath) {
              targetId = f.id;
              break;
            }
          }
        }
      }
      if (targetId == null) return null;

      final conf = ((decisionJson['confidence'] as num?)?.toDouble() ?? 0.65)
          .clamp(0.0, 0.92);
      final reason = (decisionJson['reason'] ?? 'Классификация ИИ')
          .toString()
          .trim();
      final actions = <String, dynamic>{};
      final rawTags = decisionJson['tags'];
      if (rawTags is List) {
        final tags = [
          for (final t in rawTags)
            if (t.toString().trim().isNotEmpty)
              t.toString().trim().replaceAll('#', ''),
        ].take(5).toList();
        if (tags.isNotEmpty) actions['tags'] = tags;
      }
      final rawType = decisionJson['doc_type']?.toString().trim() ?? '';
      if (const {
        'standard',
        'prescription',
        'correspondence',
        'contract',
        'recurring',
      }.contains(rawType)) {
        actions['doc_type'] = rawType;
      }

      final decision = RoutingDecision(
        documentId: documentId,
        targetFolderId: targetId,
        resolvedPath: allowed[targetId] ?? '',
        confidence: conf,
        source: config.isLocal ? 'ai_local' : 'ai_api',
        reason: reason.isEmpty ? 'Классификация ИИ' : reason,
        autoActions: actions,
      );
      _cachePut(cacheKey, decision);
      return decision;
    } catch (_) {
      return null;
    }
  }

  /// Proposes semantic folder groupings for a batch of documents without
  /// requiring predefined folders. All text is PII-redacted when configured.
  Future<
    List<({String folderPath, String reason, List<String> documentIds})>?
  >
  proposeSemanticClusters({
    required AiRoutingConfig config,
    required List<
      ({String id, String title, String issuer, String docType, String snippet})
    >
    docs,
    required String granularityLabel,
  }) async {
    if (!config.isEnabled || docs.isEmpty) return null;
    if (validateEndpoint(config) != null) return null;
    final model = config.model.trim();
    if (model.isEmpty) return null;

    String maybeRedact(String s) =>
        config.redactPii ? AiPiiRedactor.redact(s) : s;

    final docLines = [
      for (final d in docs.take(60))
        '- id="${d.id}" | title="${maybeRedact(d.title)}" | '
            'issuer="${maybeRedact(d.issuer)}" | type="${d.docType}" | '
            'snippet="${maybeRedact(d.snippet).replaceAll('\n', ' ')}"',
    ].join('\n');

    final systemPrompt =
        'Ты архитектор файлового архива DocRadar. Сгруппируй документы по смыслу '
        'в понятную 1–2 уровневую структуру папок на русском языке '
        '(уровень детализации: $granularityLabel). Используй ТОЛЬКО переданные id. '
        'Ответь ТОЛЬКО валидным JSON без markdown: '
        '{"clusters":[{"folder_path":"Тема / Подтема","reason":"почему вместе","document_ids":["id1","id2"]}]}';
    final userPrompt = 'Документы для группировки:\n$docLines';

    final base = _trimBase(config.baseUrl);
    final timeout = Duration(seconds: config.timeoutSeconds.clamp(10, 120));
    try {
      final Uri uri;
      final String payload;
      if (config.isOllama) {
        uri = Uri.parse('$base/api/chat');
        payload = jsonEncode({
          'model': model,
          'stream': false,
          'format': 'json',
          'options': {'temperature': 0.15},
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
        });
      } else {
        uri = Uri.parse(
          base.endsWith('/v1')
              ? '$base/chat/completions'
              : '$base/v1/chat/completions',
        );
        payload = jsonEncode({
          'model': model,
          'temperature': 0.15,
          'response_format': {'type': 'json_object'},
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
        });
      }
      final resp = await _post(uri, _headers(config), payload, timeout);
      if (resp.status < 200 || resp.status >= 300) return null;
      final parsedOuter = jsonDecode(resp.body);
      final content = _extractContent(parsedOuter);
      if (content == null || content.trim().isEmpty) return null;
      final json = _extractJsonObject(content);
      if (json == null) return null;
      final rawClusters = json['clusters'];
      if (rawClusters is! List) return null;
      final out =
          <({String folderPath, String reason, List<String> documentIds})>[];
      for (final item in rawClusters) {
        if (item is! Map) continue;
        final path = (item['folder_path'] ?? '').toString().trim();
        final reason = (item['reason'] ?? '').toString().trim();
        final rawIds = item['document_ids'];
        if (path.isEmpty || rawIds is! List) continue;
        final ids = [
          for (final id in rawIds)
            if (id.toString().trim().isNotEmpty) id.toString().trim(),
        ];
        if (ids.isEmpty) continue;
        out.add((folderPath: path, reason: reason, documentIds: ids));
      }
      return out.isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }

  /// Optional AI post-processing to fix OCR typos, produce a short summary and
  /// extract key fields from unstructured documents (with PII redaction).
  Future<({String cleanedText, String summary, Map<String, String> fields})?>
  enhanceOcrWithAi({
    required AiRoutingConfig config,
    required String ocrText,
    String title = '',
  }) async {
    if (!config.isEnabled || ocrText.trim().isEmpty) return null;
    if (validateEndpoint(config) != null) return null;
    final model = config.model.trim();
    if (model.isEmpty) return null;

    String maybeRedact(String s) =>
        config.redactPii ? AiPiiRedactor.redact(s) : s;
    final sample = maybeRedact(ocrText);
    final truncated = sample.length > 4500 ? sample.substring(0, 4500) : sample;
    final systemPrompt =
        'Ты редактор OCR-текста DocRadar. Исправь очевидные ошибки распознавания '
        '(например «000»→«ООО», разорванные переносы), НЕ выдумывай факты и '
        'сохраняй все метки [СКРЫТО_*]. Ответь ТОЛЬКО JSON: '
        '{"cleaned_text":"...","summary":"кратко 2 предложения","fields":{"subject":"","parties":"","penalties":""}}';
    final userPrompt = 'Документ: ${maybeRedact(title)}\nOCR:\n$truncated';
    final base = _trimBase(config.baseUrl);
    final timeout = Duration(seconds: config.timeoutSeconds.clamp(10, 120));
    try {
      final uri = config.isOllama
          ? Uri.parse('$base/api/chat')
          : Uri.parse(
              base.endsWith('/v1')
                  ? '$base/chat/completions'
                  : '$base/v1/chat/completions',
            );
      final payload = config.isOllama
          ? jsonEncode({
              'model': model,
              'stream': false,
              'format': 'json',
              'options': {'temperature': 0.1},
              'messages': [
                {'role': 'system', 'content': systemPrompt},
                {'role': 'user', 'content': userPrompt},
              ],
            })
          : jsonEncode({
              'model': model,
              'temperature': 0.1,
              'response_format': {'type': 'json_object'},
              'messages': [
                {'role': 'system', 'content': systemPrompt},
                {'role': 'user', 'content': userPrompt},
              ],
            });
      final resp = await _post(uri, _headers(config), payload, timeout);
      if (resp.status < 200 || resp.status >= 300) return null;
      final content = _extractContent(jsonDecode(resp.body));
      if (content == null || content.trim().isEmpty) return null;
      final json = _extractJsonObject(content);
      if (json == null) return null;
      final cleaned = (json['cleaned_text'] ?? '').toString().trim();
      final summary = (json['summary'] ?? '').toString().trim();
      final fields = <String, String>{};
      final rawFields = json['fields'];
      if (rawFields is Map) {
        for (final e in rawFields.entries) {
          final v = e.value?.toString().trim() ?? '';
          if (v.isNotEmpty) fields[e.key.toString()] = v;
        }
      }
      if (cleaned.isEmpty && summary.isEmpty) return null;
      return (cleanedText: cleaned, summary: summary, fields: fields);
    } catch (_) {
      return null;
    }
  }

  /// Optional multimodal Vision-OCR fallback (Ollama `qwen2.5vl`/`llava` or
  /// OpenAI-compatible vision API) for difficult handwritten/stamped scans.
  Future<String?> recognizeImageWithVisionAi({
    required AiRoutingConfig config,
    required Uint8List imageBytes,
    String? visionModel,
    String mimeType = 'image/jpeg',
  }) async {
    if (!config.isEnabled || imageBytes.isEmpty) return null;
    if (validateEndpoint(config) != null) return null;
    final model = (visionModel ?? config.model).trim();
    if (model.isEmpty) return null;

    final b64 = base64Encode(imageBytes);
    final base = _trimBase(config.baseUrl);
    final timeout = Duration(seconds: config.timeoutSeconds.clamp(15, 120));
    const prompt =
        'Точно перепиши весь печатный и рукописный текст с изображения документа '
        'на языке оригинала. Выводи только распознанный текст без комментариев.';
    try {
      final uri = config.isOllama
          ? Uri.parse('$base/api/chat')
          : Uri.parse(
              base.endsWith('/v1')
                  ? '$base/chat/completions'
                  : '$base/v1/chat/completions',
            );
      final payload = config.isOllama
          ? jsonEncode({
              'model': model,
              'stream': false,
              'messages': [
                {
                  'role': 'user',
                  'content': prompt,
                  'images': [b64],
                },
              ],
            })
          : jsonEncode({
              'model': model,
              'temperature': 0.0,
              'messages': [
                {
                  'role': 'user',
                  'content': [
                    {'type': 'text', 'text': prompt},
                    {
                      'type': 'image_url',
                      'image_url': {'url': 'data:$mimeType;base64,$b64'},
                    },
                  ],
                },
              ],
            });
      final resp = await _post(uri, _headers(config), payload, timeout);
      if (resp.status < 200 || resp.status >= 300) return null;
      final content = _extractContent(jsonDecode(resp.body));
      final trimmed = content?.trim() ?? '';
      return trimmed.isEmpty ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  static String? _extractContent(Object? outer) {
    if (outer is! Map) return null;
    final msg = outer['message'];
    if (msg is Map && msg['content'] != null) {
      return msg['content'].toString();
    }
    final choices = outer['choices'];
    if (choices is List && choices.isNotEmpty && choices.first is Map) {
      final first = choices.first as Map;
      final choiceMsg = first['message'];
      if (choiceMsg is Map && choiceMsg['content'] != null) {
        return choiceMsg['content'].toString();
      }
      if (first['text'] != null) return first['text'].toString();
    }
    return null;
  }

  static Map<String, dynamic>? _extractJsonObject(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('```')) {
      clean = clean
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    final start = clean.indexOf('{');
    final end = clean.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final obj = jsonDecode(clean.substring(start, end + 1));
      if (obj is Map) return obj.cast<String, dynamic>();
    } catch (_) {}
    return null;
  }

  static Future<({int status, String body})> _defaultPost(
    Uri uri,
    Map<String, String> headers,
    String body,
    Duration timeout,
  ) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.postUrl(uri).timeout(timeout);
      headers.forEach(req.headers.set);
      req.add(utf8.encode(body));
      final resp = await req.close().timeout(timeout);
      final text = await utf8.decoder.bind(resp).join().timeout(timeout);
      return (status: resp.statusCode, body: text);
    } finally {
      client.close(force: true);
    }
  }

  static Future<({int status, String body})> _defaultGet(
    Uri uri,
    Map<String, String> headers,
    Duration timeout,
  ) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      headers.forEach(req.headers.set);
      final resp = await req.close().timeout(timeout);
      final text = await utf8.decoder.bind(resp).join().timeout(timeout);
      return (status: resp.statusCode, body: text);
    } finally {
      client.close(force: true);
    }
  }
}
