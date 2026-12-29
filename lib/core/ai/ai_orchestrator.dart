import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as d;
import 'package:uuid/uuid.dart';

import '../crypto/e2ee_v2.dart';
import '../database/app_database.dart';
import 'ai_privacy_gate.dart';
import 'reversible_pii_redactor.dart';

typedef AiOrchestratorHttpPost =
    Future<({int status, String body})> Function(
      Uri uri,
      Map<String, String> headers,
      String body,
      Duration timeout,
    );

class AiProviderPreset {
  const AiProviderPreset({
    required this.key,
    required this.name,
    required this.providerType,
    required this.endpoint,
    required this.modelId,
    required this.priorityOrder,
    this.supportsVision = false,
    this.allowRedactedCloud = false,
  });

  final String key;
  final String name;
  final String providerType;
  final String endpoint;
  final String modelId;
  final int priorityOrder;
  final bool supportsVision;
  final bool allowRedactedCloud;

  static const List<AiProviderPreset> catalog = [
    AiProviderPreset(
      key: 'gemini_free',
      name: 'Google Gemini Flash (Free Tier)',
      providerType: 'gemini_free',
      endpoint: 'https://generativelanguage.googleapis.com/v1beta',
      modelId: 'gemini-2.0-flash',
      priorityOrder: 10,
      supportsVision: true,
      allowRedactedCloud: true,
    ),
    AiProviderPreset(
      key: 'groq',
      name: 'Groq Cloud (Free Tier)',
      providerType: 'openai_compat',
      endpoint: 'https://api.groq.com/openai/v1',
      modelId: 'llama-3.3-70b-versatile',
      priorityOrder: 20,
      allowRedactedCloud: true,
    ),
    AiProviderPreset(
      key: 'cerebras',
      name: 'Cerebras Cloud',
      providerType: 'openai_compat',
      endpoint: 'https://api.cerebras.ai/v1',
      modelId: 'llama-3.3-70b',
      priorityOrder: 30,
      allowRedactedCloud: true,
    ),
    AiProviderPreset(
      key: 'openrouter_free',
      name: 'OpenRouter Free',
      providerType: 'openai_compat',
      endpoint: 'https://openrouter.ai/api/v1',
      modelId: 'meta-llama/llama-3.3-70b-instruct:free',
      priorityOrder: 40,
      allowRedactedCloud: true,
    ),
    AiProviderPreset(
      key: 'local_ollama',
      name: 'Ollama (Локально)',
      providerType: 'local_ollama',
      endpoint: 'http://127.0.0.1:11434',
      modelId: 'qwen2.5:7b',
      priorityOrder: 5,
      supportsVision: true,
    ),
    AiProviderPreset(
      key: 'local_llamacpp',
      name: 'llama.cpp Server (Локально)',
      providerType: 'local_llamacpp',
      endpoint: 'http://127.0.0.1:8080/v1',
      modelId: 'qwen2.5-7b-instruct',
      priorityOrder: 6,
    ),
  ];
}

class AiOrchestratorResponse {
  const AiOrchestratorResponse({
    required this.text,
    required this.providerId,
    required this.providerName,
    required this.wasRedacted,
    required this.piiReplacements,
    required this.failedOverFrom,
  });

  final String text;
  final String providerId;
  final String providerName;
  final bool wasRedacted;
  final int piiReplacements;
  final List<String> failedOverFrom;
}

/// Hybrid AI orchestrator implementing TZ v2.0 §5.1:
/// - Iron Curtain `AiPrivacyGate` (`AIRGAPPED_LOCAL_ONLY` never hits cloud)
/// - Reversible PII redaction (`ReversiblePiiRedactor`) + `zeroize()`
/// - Automatic failover cascade (Gemini Free -> Groq -> Cerebras -> OpenRouter)
/// - Encrypted API keys stored in `ai_providers.encrypted_api_key_blob`
///   using `K_AI_SECRETS` (AES-256-GCM)
class AiOrchestrator {
  AiOrchestrator({
    required this.db,
    required this.aiSecretsKeyProvider,
    AiOrchestratorHttpPost? httpPost,
    Uuid? uuid,
  }) : _post = httpPost ?? _dioPost,
       _uuid = uuid ?? const Uuid();

  final AppDatabase db;
  final Uint8List Function() aiSecretsKeyProvider;
  final AiOrchestratorHttpPost _post;
  final Uuid _uuid;

  static bool isLocalProviderType(String type) =>
      type == 'local_ollama' ||
      type == 'local_llamacpp' ||
      type == 'local_mistralrs';

  Future<List<AiProviderRow>> listProviders() =>
      (db.select(db.aiProviders)
            ..orderBy([
              (t) => d.OrderingTerm.asc(t.priorityOrder),
              (t) => d.OrderingTerm.asc(t.name),
            ]))
          .get();

  Future<AiProviderRow> saveProvider({
    String? id,
    required String name,
    required String providerType,
    required String endpointOrBotUsername,
    required String modelId,
    String? apiKeyPlaintext,
    bool supportsVision = false,
    bool allowRedactedCloud = false,
    int priorityOrder = 100,
    bool isEnabled = true,
  }) async {
    final rowId = (id == null || id.isEmpty) ? _uuid.v4() : id;
    Uint8List? encKey;
    if (apiKeyPlaintext != null && apiKeyPlaintext.trim().isNotEmpty) {
      final k = aiSecretsKeyProvider();
      encKey = await E2eeV2Engine.encryptAiSecret(apiKeyPlaintext.trim(), k);
    } else if (id != null && id.isNotEmpty) {
      final existing =
          await (db.select(db.aiProviders)..where((t) => t.id.equals(id)))
              .getSingleOrNull();
      encKey = existing?.encryptedApiKeyBlob;
    }

    final companion = AiProvidersCompanion.insert(
      id: rowId,
      name: name.trim(),
      providerType: providerType.trim(),
      endpointOrBotUsername: endpointOrBotUsername.trim(),
      modelId: modelId.trim(),
      encryptedApiKeyBlob: d.Value(encKey),
      supportsVision: d.Value(supportsVision ? 1 : 0),
      allowRedactedCloud: d.Value(allowRedactedCloud ? 1 : 0),
      priorityOrder: d.Value(priorityOrder),
      isEnabled: d.Value(isEnabled ? 1 : 0),
      createdAtUtc: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    await db.into(db.aiProviders).insertOnConflictUpdate(companion);
    return (db.select(db.aiProviders)..where((t) => t.id.equals(rowId)))
        .getSingle();
  }

  Future<void> setProviderEnabled(String id, bool enabled) async {
    await (db.update(db.aiProviders)..where((t) => t.id.equals(id))).write(
      AiProvidersCompanion(isEnabled: d.Value(enabled ? 1 : 0)),
    );
  }

  Future<void> deleteProvider(String id) async {
    await (db.delete(db.aiProviders)..where((t) => t.id.equals(id))).go();
  }

  Future<String?> _decryptKey(AiProviderRow row) async {
    final blob = row.encryptedApiKeyBlob;
    if (blob == null || blob.isEmpty) return null;
    try {
      return await E2eeV2Engine.decryptAiSecret(blob, aiSecretsKeyProvider());
    } catch (_) {
      return null;
    }
  }

  /// Executes a prompt across eligible enabled providers in priority order,
  /// enforcing [AiPrivacyGate] strictly before any network call.
  Future<AiOrchestratorResponse> complete({
    required AiPrivacyTier tier,
    required String systemPrompt,
    required String userPrompt,
    List<String> customRedactionTerms = const [],
    bool requireJson = false,
    Uint8List? imageBytes,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final all = (await listProviders()).where((p) => p.isEnabled == 1).toList();
    final eligible = all.where((p) {
      final isLocal = isLocalProviderType(p.providerType);
      if (tier == AiPrivacyTier.airgappedLocalOnly) return isLocal;
      if (tier == AiPrivacyTier.piiRedactedCloud && !isLocal) {
        return p.allowRedactedCloud == 1;
      }
      return true;
    }).toList();

    if (eligible.isEmpty) {
      if (tier == AiPrivacyTier.airgappedLocalOnly) {
        throw const SecurityBreachException(
          'AIRGAPPED_LOCAL_ONLY: нет активного локального AI-провайдера (Ollama / llama.cpp). Внешние запросы заблокированы.',
        );
      }
      throw StateError('Нет активного AI-провайдера для уровня ${tier.dbValue}.');
    }

    final failedOver = <String>[];
    Object? lastError;

    for (final provider in eligible) {
      final isLocal = isLocalProviderType(provider.providerType);
      // Hard assertion before touching any socket.
      AiPrivacyGate.assertProviderAllowed(
        tier: tier,
        isLocalProvider: isLocal,
        providerName: provider.name,
      );

      final shouldRedact =
          !isLocal && tier == AiPrivacyTier.piiRedactedCloud;
      PiiRedactionSession? sysSession;
      PiiRedactionSession? userSession;
      try {
        final effectiveSys = shouldRedact
            ? (sysSession = ReversiblePiiRedactor.redact(
                systemPrompt,
                customTerms: customRedactionTerms,
              )).redactedText
            : systemPrompt;
        final effectiveUser = shouldRedact
            ? (userSession = ReversiblePiiRedactor.redact(
                userPrompt,
                customTerms: customRedactionTerms,
              )).redactedText
            : userPrompt;

        final apiKey = await _decryptKey(provider);
        final rawText = await _dispatch(
          provider: provider,
          apiKey: apiKey,
          systemPrompt: effectiveSys,
          userPrompt: effectiveUser,
          requireJson: requireJson,
          imageBytes: imageBytes,
          timeout: timeout,
        );

        var finalOut = rawText;
        if (userSession != null) finalOut = userSession.rehydrate(finalOut);
        if (sysSession != null) finalOut = sysSession.rehydrate(finalOut);

        return AiOrchestratorResponse(
          text: finalOut,
          providerId: provider.id,
          providerName: provider.name,
          wasRedacted: shouldRedact,
          piiReplacements:
              (sysSession?.replacementCount ?? 0) +
              (userSession?.replacementCount ?? 0),
          failedOverFrom: failedOver,
        );
      } catch (e) {
        if (e is SecurityBreachException) rethrow;
        lastError = e;
        failedOver.add(provider.name);
      } finally {
        sysSession?.zeroize();
        userSession?.zeroize();
      }
    }

    throw StateError('Все AI-провайдеры недоступны. Последняя ошибка: $lastError');
  }

  Future<String> _dispatch({
    required AiProviderRow provider,
    required String? apiKey,
    required String systemPrompt,
    required String userPrompt,
    required bool requireJson,
    required Uint8List? imageBytes,
    required Duration timeout,
  }) async {
    final base = provider.endpointOrBotUsername
        .trim()
        .replaceAll(RegExp(r'/+$'), '');

    if (provider.providerType == 'gemini_free') {
      final key = (apiKey ?? '').trim();
      final uri = Uri.parse(
        '$base/models/${provider.modelId}:generateContent?key=$key',
      );
      final parts = <Map<String, dynamic>>[
        {'text': userPrompt},
        if (imageBytes != null && imageBytes.isNotEmpty)
          {
            'inlineData': {
              'mimeType': 'image/jpeg',
              'data': base64Encode(imageBytes),
            },
          },
      ];
      final body = jsonEncode({
        'systemInstruction': {
          'parts': [
            {'text': systemPrompt},
          ],
        },
        'contents': [
          {'role': 'user', 'parts': parts},
        ],
        'generationConfig': {
          'temperature': 0.15,
          if (requireJson) 'responseMimeType': 'application/json',
        },
      });
      final resp = await _post(
        uri,
        const {'Content-Type': 'application/json'},
        body,
        timeout,
      );
      if (resp.status < 200 || resp.status >= 300) {
        throw StateError('Gemini HTTP ${resp.status}');
      }
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final cands = (decoded['candidates'] as List? ?? const []);
      if (cands.isEmpty) throw StateError('Empty Gemini response');
      final content = (cands.first as Map)['content'] as Map?;
      final outParts = (content?['parts'] as List? ?? const []);
      return outParts
          .map((p) => (p as Map)['text']?.toString() ?? '')
          .join()
          .trim();
    }

    if (provider.providerType == 'local_ollama') {
      final uri = Uri.parse('$base/api/chat');
      final body = jsonEncode({
        'model': provider.modelId,
        'stream': false,
        if (requireJson) 'format': 'json',
        'options': {'temperature': 0.15},
        'messages': [
          {'role': 'system', 'content': systemPrompt},
          {
            'role': 'user',
            'content': userPrompt,
            if (imageBytes != null && imageBytes.isNotEmpty)
              'images': [base64Encode(imageBytes)],
          },
        ],
      });
      final resp = await _post(
        uri,
        const {'Content-Type': 'application/json'},
        body,
        timeout,
      );
      if (resp.status < 200 || resp.status >= 300) {
        throw StateError('Ollama HTTP ${resp.status}');
      }
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      return ((decoded['message'] as Map?)?['content'] ?? '').toString().trim();
    }

    if (provider.providerType == 'tg_bot') {
      throw StateError(
        'Telegram AI-бот адаптер требует активного MTProto-клиента OmniCore.',
      );
    }

    // OpenAI-compatible (Groq, Cerebras, OpenRouter, Cloudflare, llama.cpp).
    final endpoint = base.endsWith('/v1')
        ? '$base/chat/completions'
        : '$base/v1/chat/completions';
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (apiKey != null && apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
    };
    final body = jsonEncode({
      'model': provider.modelId,
      'temperature': 0.15,
      if (requireJson) 'response_format': {'type': 'json_object'},
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': userPrompt},
      ],
    });
    final resp = await _post(Uri.parse(endpoint), headers, body, timeout);
    if (resp.status < 200 || resp.status >= 300) {
      throw StateError('OpenAI-compat HTTP ${resp.status}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final choices = (decoded['choices'] as List? ?? const []);
    if (choices.isEmpty) throw StateError('Empty OpenAI-compat response');
    return (((choices.first as Map)['message'] as Map?)?['content'] ?? '')
        .toString()
        .trim();
  }

  static Future<({int status, String body})> _dioPost(
    Uri uri,
    Map<String, String> headers,
    String body,
    Duration timeout,
  ) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: timeout,
        sendTimeout: timeout,
        receiveTimeout: timeout,
        validateStatus: (_) => true,
        responseType: ResponseType.plain,
      ),
    );
    final resp = await dio.post<String>(
      uri.toString(),
      data: body,
      options: Options(headers: headers),
    );
    return (status: resp.statusCode ?? 0, body: resp.data ?? '');
  }
}
