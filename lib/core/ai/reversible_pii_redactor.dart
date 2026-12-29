/// Holds a reversible token→original PII mapping in RAM only.
/// Always call [zeroize] in a `finally` block (and on Panic Lock).
class PiiRedactionSession {
  PiiRedactionSession({
    required this.redactedText,
    required Map<String, String> tokenToOriginal,
  }) : _tokenToOriginal = tokenToOriginal;

  final String redactedText;
  final Map<String, String> _tokenToOriginal;

  int get replacementCount => _tokenToOriginal.length;

  /// Restores original sensitive values locally in RAM before UI display.
  String rehydrate(String text) {
    var out = text;
    // Longest tokens first to prevent partial prefix collisions.
    final entries = _tokenToOriginal.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in entries) {
      out = out.replaceAll(entry.key, entry.value);
    }
    return out;
  }

  /// Drops all in-memory PII references deterministically.
  void zeroize() {
    _tokenToOriginal.clear();
  }
}

/// Deterministic, reversible Russian PII depersonalizer (TZ v2.0 §0 & §5.2).
/// Replaces FIO, legal entities, INN, SNILS, passports, phones, emails,
/// accounts/cards, and user-defined stop-terms with numbered tokens such as
/// `[ФИО_1]`, `[ОРГ_1]`, `[ИНН_1]`, `[СНИЛС_1]`, `[ПАСПОРТ_1]`, `[ТЕЛ_1]`,
/// `[EMAIL_1]`, `[СЧЁТ_1]`, `[РЕКВИЗИТ_1]`.
class ReversiblePiiRedactor {
  const ReversiblePiiRedactor._();

  static final RegExp _email = RegExp(
    r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}',
  );
  static final RegExp _snils = RegExp(r'(?<!\d)\d{3}-\d{3}-\d{3}\s\d{2}(?!\d)');
  static final RegExp _passportLabeled = RegExp(
    r'(?:паспорт[^\d]{0,18})?(\d{2}\s?\d{2}\s\d{6})(?!\d)',
    caseSensitive: false,
  );
  static final RegExp _innLabeled = RegExp(
    r'(?:инн[^\d]{0,10})(\d{10,12})(?!\d)',
    caseSensitive: false,
  );
  static final RegExp _accountOrCard = RegExp(r'(?<!\d)\d{16,20}(?!\d)');
  static final RegExp _phone = RegExp(
    r'(?<!\d)(?:\+7|8)[\s\-\(]*\d{3}[\s\-\)]*\d{3}[\s\-]*\d{2}[\s\-]*\d{2}(?!\d)',
  );
  static final RegExp _orgQuoted = RegExp(
    r'(?:ООО|АО|ПАО|ЗАО|ОАО|ФГБУ|ГБУ|МУП|ГУП)\s+[«"][^»"\n]{2,64}[»"]',
  );
  static final RegExp _fioFull = RegExp(
    r'(?<![А-ЯЁа-яё])[А-ЯЁ][а-яё]{1,24}\s+[А-ЯЁ][а-яё]{1,24}\s+[А-ЯЁ][а-яё]{3,28}(?:вич|вна|ич|на|оглы|кызы)(?![А-ЯЁа-яё])',
  );
  static final RegExp _fioInitials = RegExp(
    r'(?<![А-ЯЁа-яё])[А-ЯЁ][а-яё]{2,24}\s+[А-ЯЁ]\.\s?[А-ЯЁ]\.',
  );

  static PiiRedactionSession redact(
    String raw, {
    List<String> customTerms = const [],
  }) {
    final origToToken = <String, String>{};
    final tokenToOrig = <String, String>{};
    final counters = <String, int>{};

    String tokenFor(String category, String value) {
      final norm = value.trim();
      final existing = origToToken[norm];
      if (existing != null) return existing;
      final n = (counters[category] ?? 0) + 1;
      counters[category] = n;
      final token = '[${category}_$n]';
      origToToken[norm] = token;
      tokenToOrig[token] = norm;
      return token;
    }

    var out = raw;

    // 1. User-defined custom confidential terms (longest first).
    final customSorted = customTerms
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final term in customSorted) {
      if (out.contains(term)) {
        out = out.replaceAll(term, tokenFor('РЕКВИЗИТ', term));
      }
    }

    // 2. Structured identifiers & contacts.
    out = out.replaceAllMapped(_email, (m) => tokenFor('EMAIL', m.group(0)!));
    out = out.replaceAllMapped(_snils, (m) => tokenFor('СНИЛС', m.group(0)!));
    out = out.replaceAllMapped(_innLabeled, (m) {
      final digits = m.group(1)!;
      final full = m.group(0)!;
      return full.replaceFirst(digits, tokenFor('ИНН', digits));
    });
    out = out.replaceAllMapped(_passportLabeled, (m) {
      final digits = m.group(1)!;
      final full = m.group(0)!;
      return full.replaceFirst(digits, tokenFor('ПАСПОРТ', digits));
    });
    out = out.replaceAllMapped(
      _accountOrCard,
      (m) => tokenFor('СЧЁТ', m.group(0)!),
    );
    out = out.replaceAllMapped(_phone, (m) => tokenFor('ТЕЛ', m.group(0)!));

    // 3. Legal entities and Russian personal names.
    out = out.replaceAllMapped(
      _orgQuoted,
      (m) => tokenFor('ОРГ', m.group(0)!),
    );
    out = out.replaceAllMapped(_fioFull, (m) => tokenFor('ФИО', m.group(0)!));
    out = out.replaceAllMapped(
      _fioInitials,
      (m) => tokenFor('ФИО', m.group(0)!),
    );

    return PiiRedactionSession(
      redactedText: out,
      tokenToOriginal: tokenToOrig,
    );
  }
}
