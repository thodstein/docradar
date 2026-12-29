import 'dart:convert';

import 'package:drift/drift.dart' as d;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';

/// Iron Curtain AI privacy classification tiers (TZ v2.0 §0).
enum AiPrivacyTier {
  /// Default for all new files & protected folders: zero network egress.
  airgappedLocalOnly('AIRGAPPED_LOCAL_ONLY', 'Только локально (Air-Gap)'),

  /// Cloud API allowed ONLY after reversible local PII redaction.
  piiRedactedCloud('PII_REDACTED_CLOUD', 'Облако после обезличивания ПДн'),

  /// Direct cloud transmission permitted (public laws/templates/GOSTs only).
  openCloudAllowed('OPEN_CLOUD_ALLOWED', 'Открытое облако');

  const AiPrivacyTier(this.dbValue, this.labelRu);
  final String dbValue;
  final String labelRu;

  static AiPrivacyTier fromDb(String? raw) => AiPrivacyTier.values.firstWhere(
    (e) => e.dbValue == raw,
    orElse: () => AiPrivacyTier.airgappedLocalOnly,
  );

  /// Returns the stricter (more private) of two tiers.
  static AiPrivacyTier strictest(AiPrivacyTier a, AiPrivacyTier b) {
    if (a == airgappedLocalOnly || b == airgappedLocalOnly) {
      return airgappedLocalOnly;
    }
    if (a == piiRedactedCloud || b == piiRedactedCloud) {
      return piiRedactedCloud;
    }
    return openCloudAllowed;
  }
}

/// Raised when any code attempts to route `AIRGAPPED_LOCAL_ONLY` content to a
/// non-local cloud provider or Telegram bot (TZ v2.0 §0 Hard Guardrail).
class SecurityBreachException implements Exception {
  const SecurityBreachException(this.message);
  final String message;

  @override
  String toString() => 'SecurityBreachException: $message';
}

/// Evaluates and enforces `ai_privacy_rules` for documents and folders.
class AiPrivacyGate {
  const AiPrivacyGate({this.db});

  final AppDatabase? db;

  static void assertProviderAllowed({
    required AiPrivacyTier tier,
    required bool isLocalProvider,
    String providerName = 'provider',
  }) {
    if (tier == AiPrivacyTier.airgappedLocalOnly && !isLocalProvider) {
      throw SecurityBreachException(
        'Политика AIRGAPPED_LOCAL_ONLY запрещает отправку в внешний провайдер «$providerName».',
      );
    }
  }

  Future<AiPrivacyTier> resolveTier({
    String? documentId,
    List<String> ancestorFolderIds = const [],
  }) async {
    final database = db;
    if (database == null) return AiPrivacyTier.airgappedLocalOnly;

    if (documentId != null && documentId.isNotEmpty) {
      final docRule =
          await (database.select(database.aiPrivacyRules)
                ..where(
                  (t) =>
                      t.scopeType.equals('DOCUMENT') &
                      t.scopeId.equals(documentId),
                ))
              .getSingleOrNull();
      if (docRule != null) {
        return AiPrivacyTier.fromDb(docRule.aiPrivacyTier);
      }
    }

    for (final fid in ancestorFolderIds) {
      final fRule =
          await (database.select(database.aiPrivacyRules)
                ..where(
                  (t) => t.scopeType.equals('FOLDER') & t.scopeId.equals(fid),
                ))
              .getSingleOrNull();
      if (fRule != null) {
        return AiPrivacyTier.fromDb(fRule.aiPrivacyTier);
      }
    }

    // Strict default: all unclassified documents stay strictly air-gapped.
    return AiPrivacyTier.airgappedLocalOnly;
  }

  Future<List<String>> resolveCustomTerms({
    String? documentId,
    List<String> ancestorFolderIds = const [],
  }) async {
    final database = db;
    if (database == null) return const [];
    final terms = <String>{};
    Future<void> collect(String scopeType, String scopeId) async {
      final row =
          await (database.select(database.aiPrivacyRules)
                ..where(
                  (t) =>
                      t.scopeType.equals(scopeType) &
                      t.scopeId.equals(scopeId),
                ))
              .getSingleOrNull();
      final raw = row?.customRedactionTermsJson;
      if (raw == null || raw.isEmpty) return;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final s = item.toString().trim();
            if (s.isNotEmpty) terms.add(s);
          }
        }
      } catch (_) {}
    }

    if (documentId != null && documentId.isNotEmpty) {
      await collect('DOCUMENT', documentId);
    }
    for (final fid in ancestorFolderIds) {
      await collect('FOLDER', fid);
    }
    return terms.toList();
  }

  Future<void> setRule({
    required String scopeType,
    required String scopeId,
    required AiPrivacyTier tier,
    List<String> customRedactionTerms = const [],
  }) async {
    final database = db;
    if (database == null) return;
    final existing =
        await (database.select(database.aiPrivacyRules)
              ..where(
                (t) =>
                    t.scopeType.equals(scopeType) & t.scopeId.equals(scopeId),
              ))
            .getSingleOrNull();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final termsJson = customRedactionTerms.isEmpty
        ? null
        : jsonEncode(
            customRedactionTerms
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList(),
          );
    final companion = AiPrivacyRulesCompanion.insert(
      id: existing?.id ?? const Uuid().v4(),
      scopeType: scopeType,
      scopeId: scopeId,
      aiPrivacyTier: d.Value(tier.dbValue),
      customRedactionTermsJson: d.Value(termsJson),
      updatedAtUtc: nowMs,
    );
    await database.into(database.aiPrivacyRules).insertOnConflictUpdate(companion);
  }
}
