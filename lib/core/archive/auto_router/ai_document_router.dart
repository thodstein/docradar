import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
  const AiFolderOption({required this.id, required this.path});
  final String id;
  final String path;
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
      for (final f in limitedFolders) '- id="${f.id}" | path="${f.path}"',
    ].join('\n');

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

      return RoutingDecision(
        documentId: documentId,
        targetFolderId: targetId,
        resolvedPath: allowed[targetId] ?? '',
        confidence: conf,
        source: config.isLocal ? 'ai_local' : 'ai_api',
        reason: reason.isEmpty ? 'Классификация ИИ' : reason,
        autoActions: actions,
      );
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
