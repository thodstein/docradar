/// Deterministic pure-Dart RU/EN tokenizer and light stemmer. Used by the
/// offline AutoRouterEngine; no network or external NLP dependencies.
class TextTokenizer {
  const TextTokenizer._();

  static const _stopwords = <String>{
    'и',
    'в',
    'во',
    'на',
    'по',
    'для',
    'от',
    'до',
    'с',
    'со',
    'к',
    'ко',
    'о',
    'об',
    'из',
    'за',
    'при',
    'без',
    'что',
    'как',
    'это',
    'или',
    'а',
    'но',
    'не',
    'ни',
    'ли',
    'же',
    'бы',
    'то',
    'так',
    'его',
    'ее',
    'их',
    'вы',
    'мы',
    'он',
    'она',
    'оно',
    'они',
    'также',
    'после',
    'перед',
    'между',
    'через',
    'над',
    'под',
    'был',
    'была',
    'было',
    'были',
    'будет',
    'если',
    'the',
    'and',
    'for',
    'of',
    'to',
    'in',
    'on',
    'with',
    'by',
    'from',
    'or',
    'is',
    'are',
    'was',
    'were',
    'be',
    'been',
    'this',
    'that',
    'at',
    'as',
    'an',
    'a',
    'it',
    'its',
    'document',
    'no',
  };

  static const _suffixes = <String>[
    'иями',
    'ями',
    'ами',
    'ией',
    'иях',
    'ях',
    'ого',
    'его',
    'ому',
    'ему',
    'ыми',
    'ими',
    'ешься',
    'ится',
    'иться',
    'ться',
    'ить',
    'ать',
    'ять',
    'ешь',
    'ет',
    'ут',
    'ют',
    'ат',
    'ят',
    'ию',
    'ия',
    'ие',
    'ии',
    'ью',
    'ов',
    'ев',
    'ей',
    'ой',
    'ий',
    'ый',
    'ая',
    'ое',
    'ые',
    'ие',
    'ую',
    'юю',
    'ах',
    'ях',
    'ом',
    'ем',
    'ам',
    'ям',
    'ы',
    'и',
    'а',
    'я',
    'у',
    'ю',
    'е',
    'о',
    'ь',
    'й',
  ];

  static final _nonWord = RegExp(r'[^a-zа-я0-9]+', unicode: true);

  static String normalize(String? raw) => (raw ?? '')
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(_nonWord, ' ')
      .trim();

  /// Light Snowball-like suffix stripping (keeps short tokens intact).
  static String stem(String token) {
    var t = token.toLowerCase().replaceAll('ё', 'е');
    if (t.length <= 3) return t;
    for (final suffix in _suffixes) {
      if (t.length - suffix.length >= 3 && t.endsWith(suffix)) {
        t = t.substring(0, t.length - suffix.length);
        break;
      }
    }
    if (t.length > 4) {
      for (final suffix in const ['ing', 'ed', 'es', 's']) {
        if (t.length - suffix.length >= 3 && t.endsWith(suffix)) {
          t = t.substring(0, t.length - suffix.length);
          break;
        }
      }
    }
    return t;
  }

  static List<String> tokenize(
    String? raw, {
    int minLength = 2,
    bool removeStopwords = true,
  }) {
    final normalized = normalize(raw);
    if (normalized.isEmpty) return const [];
    final out = <String>[];
    for (final word in normalized.split(' ')) {
      if (word.isEmpty) continue;
      if (removeStopwords && _stopwords.contains(word)) continue;
      if (word.length < minLength && !RegExp(r'^\d+$').hasMatch(word)) {
        continue;
      }
      final stemmed = stem(word);
      if (stemmed.isEmpty) continue;
      out.add(stemmed);
    }
    return out;
  }

  static List<String> bigrams(List<String> tokens) {
    if (tokens.length < 2) return const [];
    return [
      for (var i = 0; i + 1 < tokens.length; i++)
        '${tokens[i]} ${tokens[i + 1]}',
    ];
  }

  static List<String> trigrams(List<String> tokens) {
    if (tokens.length < 3) return const [];
    return [
      for (var i = 0; i + 2 < tokens.length; i++)
        '${tokens[i]} ${tokens[i + 1]} ${tokens[i + 2]}',
    ];
  }

  /// Domain synonym expansion for RU regulatory / personal document classes.
  static const Map<String, List<String>> _domainSynonyms = {
    'пожнадзор': ['мчс', 'гпн', 'пожарн'],
    'гпн': ['мчс', 'пожарн'],
    'аупт': ['пожарн', 'тушен'],
    'соуэ': ['пожарн', 'сигнализац'],
    'апс': ['пожарн', 'сигнализац'],
    'птм': ['пожарн', 'обучен'],
    'потб': ['транспортн', 'безопасн'],
    'итсотб': ['транспортн', 'безопасн'],
    'уган': ['ространснадзор', 'транспортн'],
    'упд': ['договор', 'акт'],
    'торг': ['договор', 'акт'],
    'осаго': ['авто', 'полис'],
    'каско': ['авто', 'полис'],
    'стс': ['авто'],
    'птс': ['авто'],
    'егрн': ['росреестр', 'недвижим'],
    'зсго': ['го', 'чс'],
    'кчс': ['го', 'чс'],
  };

  /// Weighted term counts from document fields (title/issuer repeated twice),
  /// including unigrams, bigrams, trigrams and RU domain synonym signals.
  static Map<String, int> documentTermCounts({
    required String title,
    String issuer = '',
    String ownerName = '',
    String ocrText = '',
  }) {
    final counts = <String, int>{};
    void add(String text, int multiplier) {
      final tokens = tokenize(text);
      for (final t in tokens) {
        counts[t] = (counts[t] ?? 0) + multiplier;
        final syns = _domainSynonyms[t];
        if (syns != null) {
          for (final s in syns) {
            counts[s] = (counts[s] ?? 0) + 1;
          }
        }
      }
      for (final bg in bigrams(tokens)) {
        counts[bg] = (counts[bg] ?? 0) + 1;
      }
      for (final tg in trigrams(tokens)) {
        counts[tg] = (counts[tg] ?? 0) + 1;
      }
    }

    add(title, 2);
    add(issuer, 2);
    add(ownerName, 1);
    if (ocrText.length > 20000) {
      add(ocrText.substring(0, 20000), 1);
    } else {
      add(ocrText, 1);
    }
    return counts;
  }

  /// All tokens including stopwords preserved as stemmed text for phrase
  /// matching by name/title.
  static String stemmedText(String? raw) =>
      tokenize(raw, minLength: 2, removeStopwords: false).join(' ');
}
