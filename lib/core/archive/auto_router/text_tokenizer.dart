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

  static final _ruVowel = RegExp(r'[аеиоуыэюя]', unicode: true);
  static final _nonWord = RegExp(r'[^a-zа-я0-9]+', unicode: true);

  static String normalize(String? raw) => (raw ?? '')
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(_nonWord, ' ')
      .trim();

  static const _ruPerfectiveGerund = <String>[
    'вшись',
    'вши',
    'ившись',
    'ывшись',
    'ивши',
    'ывши',
    'в',
  ];
  static const _ruAdjective = <String>[
    'ее',
    'ие',
    'ые',
    'ое',
    'ими',
    'ыми',
    'ей',
    'ий',
    'ый',
    'ой',
    'ем',
    'им',
    'ым',
    'ом',
    'его',
    'ого',
    'ему',
    'ому',
    'их',
    'ых',
    'ую',
    'юю',
    'ая',
    'яя',
    'ою',
    'ею',
  ];
  static const _ruParticiple = <String>[
    'ивш',
    'ывш',
    'ующ',
    'ем',
    'нн',
    'вш',
    'ющ',
    'щ',
  ];
  static const _ruReflexive = <String>['ся', 'сь'];
  static const _ruVerb = <String>[
    'ила',
    'ыла',
    'ена',
    'ейте',
    'уйте',
    'ите',
    'или',
    'ыли',
    'ей',
    'уй',
    'ил',
    'ыл',
    'им',
    'ым',
    'ен',
    'ило',
    'ыло',
    'ено',
    'ят',
    'ует',
    'уют',
    'ит',
    'ыт',
    'ены',
    'ить',
    'ыть',
    'ишь',
    'ую',
    'ю',
    'ла',
    'на',
    'ете',
    'йте',
    'ли',
    'й',
    'л',
    'ем',
    'н',
    'ло',
    'но',
    'ет',
    'ют',
    'ны',
    'ть',
    'ешь',
    'нно',
  ];
  static const _ruNoun = <String>[
    'иями',
    'ями',
    'ами',
    'ией',
    'иях',
    'ях',
    'иям',
    'ием',
    'ам',
    'ем',
    'ах',
    'ов',
    'ев',
    'ей',
    'ий',
    'ию',
    'ью',
    'ия',
    'ья',
    'ие',
    'ье',
    'ом',
    'ем',
    'ям',
    'ою',
    'ею',
    'ии',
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

  static String? _stripOne(String rv, List<String> suffixes) {
    for (final s in suffixes) {
      if (rv.endsWith(s)) return rv.substring(0, rv.length - s.length);
    }
    return null;
  }

  /// Russian Snowball-style RV-region stemmer with light English stemming.
  /// Keeps short tokens and acronyms (`<= 3` chars) intact.
  static String stem(String token) {
    var t = token.toLowerCase().replaceAll('ё', 'е');
    if (t.length <= 3) return t;
    final vowelMatch = _ruVowel.firstMatch(t);
    if (vowelMatch != null) {
      final split = vowelMatch.end;
      if (split >= t.length) return t;
      final head = t.substring(0, split);
      var rv = t.substring(split);

      // Step 1: inflectional endings.
      final pg = _stripOne(rv, _ruPerfectiveGerund);
      if (pg != null) {
        rv = pg;
      } else {
        rv = _stripOne(rv, _ruReflexive) ?? rv;
        final adj = _stripOne(rv, _ruAdjective);
        if (adj != null) {
          rv = _stripOne(adj, _ruParticiple) ?? adj;
        } else {
          final verb = _stripOne(rv, _ruVerb);
          if (verb != null) {
            rv = verb;
          } else {
            rv = _stripOne(rv, _ruNoun) ?? rv;
          }
        }
      }

      // Step 2: trailing 'и'.
      if (rv.endsWith('и') && (head.length + rv.length - 1) >= 3) {
        rv = rv.substring(0, rv.length - 1);
      }

      // Step 3: derivational suffix 'ост'/'ость' when word stays long enough.
      if (rv.endsWith('ость') && (head.length + rv.length - 4) >= 3) {
        rv = rv.substring(0, rv.length - 4);
      } else if (rv.endsWith('ост') && (head.length + rv.length - 3) >= 3) {
        rv = rv.substring(0, rv.length - 3);
      }

      // Step 4: collapse trailing double 'нн' or strip trailing 'ь'.
      if (rv.endsWith('нн') && (head.length + rv.length - 1) >= 3) {
        rv = rv.substring(0, rv.length - 1);
      } else if (rv.endsWith('ь') && (head.length + rv.length - 1) >= 3) {
        rv = rv.substring(0, rv.length - 1);
      }

      final result = '$head$rv';
      if (result.length >= 3) return result;
    }

    // Fallback suffix stripping for Latin/English words.
    for (final suffix in const ['ation', 'ment', 'ness', 'ing', 'ed', 'es', 's']) {
      if (t.length - suffix.length >= 3 && t.endsWith(suffix)) {
        t = t.substring(0, t.length - suffix.length);
        break;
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
    'ндс': ['бухгалтер', 'налог', 'счет'],
    'фнс': ['налог', 'ифнс'],
    'ифнс': ['налог', 'фнс'],
    'счет': ['бухгалтер', 'оплат', 'счета'],
    'накладн': ['бухгалтер', 'упд', 'торг'],
    'жкх': ['коммунал', 'квартплат', 'дом'],
    'дмс': ['медицин', 'полис', 'страхов'],
    'омс': ['медицин', 'полис', 'страхов'],
    'доверен': ['юрид', 'нотариус'],
    'приказ': ['кадр', 'распоряжен'],
    'кадр': ['трудов', 'приказ', 'сотрудник'],
    'трудов': ['кадр', 'договор'],
    'налог': ['фнс', 'ифнс', 'бухгалтер'],
    'штраф': ['гибдд', 'оплат', 'постановлен'],
    'гибдд': ['авто', 'штраф', 'транспорт'],
    'ростехнадзор': ['промышлен', 'безопасн', 'надзор'],
    'роспотребнадзор': ['санпин', 'надзор', 'проверк'],
  };

  /// Expands a custom folder entry (`path`, optional `description` and explicit
  /// `keywords`) into weighted stemmed terms, bigrams and synonym signals.
  static Map<String, double> expandFolderHintTerms(
    String folderPath, {
    String description = '',
    List<String> keywords = const [],
  }) {
    final weights = <String, double>{};
    void addWeight(String term, double w) {
      if (term.isEmpty) return;
      final prev = weights[term] ?? 0;
      if (w > prev) weights[term] = w;
    }

    void addText(String raw, double baseWeight) {
      final tokens = tokenize(raw);
      for (final t in tokens) {
        addWeight(t, baseWeight);
        final syns = _domainSynonyms[t];
        if (syns != null) {
          for (final s in syns) {
            addWeight(stem(s), baseWeight * 0.7);
          }
        }
      }
      for (final bg in bigrams(tokens)) {
        addWeight(bg, baseWeight * 1.15);
      }
    }

    final segments = folderPath
        .split(RegExp(r'\s*[/\\]+\s*'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    for (var i = 0; i < segments.length; i++) {
      final isLeaf = i == segments.length - 1;
      addText(segments[i], isLeaf ? 2.5 : 1.2);
    }
    if (description.trim().isNotEmpty) {
      addText(description, 1.5);
    }
    for (final kw in keywords) {
      if (kw.trim().isNotEmpty) addText(kw, 3.0);
    }
    return weights;
  }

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
