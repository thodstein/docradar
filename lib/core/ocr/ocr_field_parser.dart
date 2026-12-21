import '../calendar/workday_calculator.dart';
import '../utils/dr_date.dart';

class OcrSuggestionChip {
  const OcrSuggestionChip({
    required this.field,
    required this.label,
    required this.value,
    this.displayValue,
    this.isDate = false,
  });

  final String field;
  final String label;
  final Object value;
  final String? displayValue;
  final bool isDate;
}

class OcrSuggestions {
  const OcrSuggestions({
    this.title,
    this.docNumber,
    this.issueDate,
    this.dueDate,
    this.issuer,
    this.ownerName,
    this.inn,
    this.ogrn,
    this.vehiclePlate,
    this.vin,
    this.passportSeriesNumber,
    this.suggestedDocType,
    this.suggestedCategory,
    this.suggestedTemplateId,
    this.deadlineMode,
    this.workdaysCount,
    this.calendarDaysCount,
    this.chips = const [],
  });

  final String? title;
  final String? docNumber;
  final DateTime? issueDate;
  final DateTime? dueDate;
  final String? issuer;
  final String? ownerName;
  final String? inn;
  final String? ogrn;
  final String? vehiclePlate;
  final String? vin;
  final String? passportSeriesNumber;
  final String? suggestedDocType;
  final String? suggestedCategory;
  final String? suggestedTemplateId;
  final String? deadlineMode;
  final int? workdaysCount;
  final int? calendarDaysCount;
  final List<OcrSuggestionChip> chips;

  bool get isEmpty => chips.isEmpty;
}

/// Deterministic offline extractor of document requisites from OCR text.
/// It never overwrites operator-entered values: the UI offers clickable chips.
class OcrFieldParser {
  OcrFieldParser({WorkdayCalculator? calendar}) : calendar = calendar ?? WorkdayCalculator.empty();

  final WorkdayCalculator calendar;

  // Date token: 12.02.2026, 12.02.26, «12» февраля 2026, 12 февраля 2026 г.
  static const String _date =
      r'(?:«?\s*(\d{1,2})\s*[»"”]?\s+(января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря)\s+(\d{4})(?:\s*г\.?)?|(\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2}))';

  static final RegExp _duePatterns = RegExp(
    '(?:'
    '(?:действител[а-яё]+|срок\\s+действия|годен|годна|годно)\\s*(?:[^\\n.]{0,30}?)?\\s*(?:до|по)\\s*:?\\s*$_date'
    '|(?:исполнить|устранить|ответить|представить|направить|оплатить|обеспечить|провести|завершить|направить\\s+ответ)'
    '(?:\\s+[^\\n.]{0,70}?)?\\s*(?:в\\s+срок\\s+)?(?:до|по|не\\s+позднее)\\s*:?\\s*$_date'
    '|(?:срок\\s+(?:исполнения|устранения|ответа|представления|проверки|действия)[^\\n.]{0,45}?)\\s*(?:истекает\\s*)?(?:до|по|не\\s+позднее)\\s*:?\\s*$_date'
    '|(?:не\\s+позднее|не\\s+позже)\\s*:?\\s*$_date'
    '|(?:срок[^\\n.]{0,50}?)\\s+(?:до|по|не\\s+позднее)\\s*:?\\s*$_date'
    ')',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _issuePatterns = RegExp(
    '(?:'
    '(?:от|выдан[ао]?|выдано|дата\\s+выдачи|дата\\s+выдачи\\s*:?|дата\\s+составления|составлено|получено|дата\\s+получения|заключен|заключён)\\s*:?\\s*$_date'
    '|(?:дата\\s+выдачи|дата\\s+получения|дата\\s+составления)\\s*:?\\s*$_date'
    ')',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _relativeDeadline = RegExp(
    r'(?:в\s+течение|в\s+срок\s+не\s+позднее|в\s+срок|срок\s+ответа\s*[-—:]?\s*|ответить\s+в\s+течение|исполнить\s+в\s+течение)\s*(\d{1,3})\s*(рабочих|рабочие|рабочих\s+дн[а-я]*|раб\.?|календарных|календарные|кал\.?|сут(?:ок|ок)?|дней|дня|дн\.?)(?:\s+(?:рабочих|календарных))?(?:\s+(?:дн[а-я]*|день|дня|дней))?',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _docNumber = RegExp(
    r'№\s*([А-ЯЁA-Z0-9][А-ЯЁA-Z0-9\-\/\.]{0,32})',
    caseSensitive: false,
  );

  static final RegExp _issuer = RegExp(
    r'(?:^|\n)\s*(?:выдан[ао]?|кем\s+выдан[ао]?|орган(?:\s+надзора|\s+выдавший)?|отправитель|контрагент|налоговый\s+орган|медорганизация|нотариус|страховая(?:\s+компания)?|подразделение)\s*[:\-—]\s*([^\n]{3,120})',
    caseSensitive: false,
  );

  static final RegExp _owner = RegExp(
    r'(?:^|\n|\s)(?:владелец(?:\s+тс)?|на\s+имя|сотрудник|объект(?:\s+проверки)?|ответственный|застрахованное\s+лицо|водитель|ФИО)\s*[:\-—]?\s*([А-ЯЁA-Z][^\n,;]{2,70})',
    caseSensitive: false,
  );

  OcrSuggestions parse(String rawText, {DateTime? today}) {
    final text = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final normalized = text.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
    if (normalized.isEmpty) return const OcrSuggestions();

    final docNumber = _findDocNumber(normalized);
    final issueDate = _findIssueDate(normalized, today ?? DateTime.now());
    final dueDate = _findDueDate(normalized, today ?? DateTime.now());

    final rel = _relativeDeadline.firstMatch(normalized);
    int? workdays;
    int? calendarDays;
    String? deadlineMode;
    if (rel != null) {
      final count = int.parse(rel.group(1)!);
      final unit = rel.group(2)!.toLowerCase();
      if (unit.startsWith('раб') || unit.startsWith('рабоч')) {
        workdays = count;
        deadlineMode = 'workdays';
      } else {
        calendarDays = count;
        deadlineMode = 'calendar';
      }
    }

    DateTime? computedDue = dueDate;
    if (computedDue == null && issueDate != null && (workdays != null || calendarDays != null)) {
      computedDue = deadlineMode == 'workdays'
          ? calendar.addWorkdays(issueDate, workdays!)
          : addCalendarDays(issueDate, calendarDays!);
    }

    final issuer = _cleanField(_firstGroup(_issuer, normalized));
    final owner = _cleanField(_firstGroup(_owner, normalized));
    final inn = RegExp(r'ИНН\s*[:\s№]*\s*(\d{10}|\d{12})(?!\d)', caseSensitive: false).firstMatch(normalized)?.group(1);
    final ogrn = RegExp(r'(?:ОГРН|ОГРНИП)\s*[:\s№]*\s*(\d{13}|\d{15})(?!\d)', caseSensitive: false).firstMatch(normalized)?.group(1);
    final vin = RegExp(r'VIN\s*[:\s№]*([A-HJ-NPR-Z0-9]{17})', caseSensitive: false).firstMatch(normalized)?.group(1)?.toUpperCase();
    final plate = RegExp(r'(?:^|[^А-ЯЁA-Z0-9])([АВЕКМНОРСТУХABEKMHOPCTYX]\d{3}[АВЕКМНОРСТУХABEKMHOPCTYX]{2}\d{2,3})(?![А-ЯЁA-Z0-9])', caseSensitive: false)
        .firstMatch(normalized)
        ?.group(1)
        ?.toUpperCase();
    final passport = RegExp(r'(?:серия\s*)?(\d{2}\s?\d{2})\s*(?:№|N|номер)\s*(\d{6})', caseSensitive: false).firstMatch(normalized)
        ?? RegExp(r'(\d{2}\s?\d{2})\s*[№N]\s*(\d{6})', caseSensitive: false).firstMatch(normalized);
    final passportSeriesNumber = passport == null ? null : '${passport.group(1)!.replaceAll(' ', '')} ${passport.group(2)}';

    final template = _detectTemplate(normalized);
    final title = _detectTitle(normalized, template);

    final suggestions = OcrSuggestions(
      title: title,
      docNumber: docNumber,
      issueDate: issueDate,
      dueDate: computedDue,
      issuer: issuer,
      ownerName: owner,
      inn: inn,
      ogrn: ogrn,
      vehiclePlate: plate,
      vin: vin,
      passportSeriesNumber: passportSeriesNumber,
      suggestedDocType: template?.docType,
      suggestedCategory: template?.category,
      suggestedTemplateId: template?.id,
      deadlineMode: deadlineMode,
      workdaysCount: workdays,
      calendarDaysCount: calendarDays,
    );
    return _withChips(suggestions);
  }

  OcrSuggestions _withChips(OcrSuggestions s) {
    final chips = <OcrSuggestionChip>[];
    void add(String field, String label, Object? value, {bool isDate = false}) {
      if (value == null) return;
      chips.add(OcrSuggestionChip(
        field: field,
        label: label,
        value: value,
        displayValue: isDate && value is DateTime ? formatDate(value) : value.toString(),
        isDate: isDate,
      ));
    }

    add('title', 'Название', s.title);
    add('doc_number', '№ документа', s.docNumber);
    add('issue_date', 'Дата выдачи / получения', s.issueDate, isDate: true);
    add('due_date', 'Срок / дедлайн', s.dueDate, isDate: true);
    if (s.workdaysCount != null) add('deadline_mode', 'Срок ответа', '${s.workdaysCount} раб. дн.', isDate: false);
    if (s.calendarDaysCount != null && s.dueDate == null) {
      add('deadline_mode', 'Срок ответа', '${s.calendarDaysCount} кал. дн.');
    }
    add('issuer', 'Орган / контрагент', s.issuer);
    add('owner_name', 'Владелец', s.ownerName);
    add('inn', 'ИНН', s.inn);
    add('ogrn', 'ОГРН', s.ogrn);
    add('vehicle_plate', 'Госномер', s.vehiclePlate);
    add('vin', 'VIN', s.vin);
    add('passport', 'Серия и номер', s.passportSeriesNumber);
    if (s.suggestedTemplateId != null) {
      add('template', 'Шаблон', _templateTitles[s.suggestedTemplateId] ?? s.suggestedTemplateId!);
      add('doc_type', 'Тип карточки', _docTypeTitles[s.suggestedDocType] ?? s.suggestedDocType!);
    }
    return OcrSuggestions(
      title: s.title,
      docNumber: s.docNumber,
      issueDate: s.issueDate,
      dueDate: s.dueDate,
      issuer: s.issuer,
      ownerName: s.ownerName,
      inn: s.inn,
      ogrn: s.ogrn,
      vehiclePlate: s.vehiclePlate,
      vin: s.vin,
      passportSeriesNumber: s.passportSeriesNumber,
      suggestedDocType: s.suggestedDocType,
      suggestedCategory: s.suggestedCategory,
      suggestedTemplateId: s.suggestedTemplateId,
      deadlineMode: s.deadlineMode,
      workdaysCount: s.workdaysCount,
      calendarDaysCount: s.calendarDaysCount,
      chips: chips,
    );
  }

  String? _findDocNumber(String text) {
    final m = _docNumber.firstMatch(text);
    if (m == null) return null;
    return m.group(1)!.replaceAll(RegExp(r'[.\-/,]+$'), '');
  }

  DateTime? _findIssueDate(String text, DateTime today) {
    for (final m in _issuePatterns.allMatches(text)) {
      final d = _dateFromJoin(m, 1, today);
      if (d != null) return d;
    }
    return null;
  }

  DateTime? _findDueDate(String text, DateTime today) {
    for (final m in _duePatterns.allMatches(text)) {
      final d = _dateFromJoin(m, 1, today);
      if (d != null) return d;
    }
    return null;
  }

  DateTime? _dateFromJoin(RegExpMatch m, int start, DateTime today) {
    // Group order in _date: dayWord, monthWord, yearWord, dayNum, monthNum, yearNum.
    String? textDate;
    if (m.groupCount >= start + 5) {
      final dWord = m.group(start);
      final mWord = m.group(start + 1);
      final yWord = m.group(start + 2);
      if (dWord != null && mWord != null && yWord != null) {
        textDate = '$dWord $mWord $yWord';
      } else {
        final day = m.group(start + 3);
        final month = m.group(start + 4);
        final year = m.group(start + 5);
        if (day != null && month != null && year != null) {
          textDate = '$day.$month.$year';
        }
      }
    }
    return parseRuDate(textDate, now: today);
  }

  String? _firstGroup(RegExp pattern, String text) {
    final m = pattern.firstMatch(text);
    if (m == null) return null;
    for (var i = 1; i <= m.groupCount; i++) {
      final g = m.group(i);
      if (g != null && g.trim().isNotEmpty) return g.trim();
    }
    return null;
  }

  String? _cleanField(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'[.,;:]+$'), '');
    if (cleaned.length < 2) return null;
    return cleaned;
  }

  static const _templates = <String, ({String id, String docType, String category, String title, String pattern})>{
    'tpl_osago': (id: 'tpl_osago', docType: 'standard', category: 'Авто', title: 'Полис ОСАГО', pattern: r'ОСАГО|СТРАХОВОЙ\s+ПОЛИС'),
    'tpl_intl_passport': (id: 'tpl_intl_passport', docType: 'standard', category: 'Личные документы', title: 'Заграничный паспорт', pattern: r'ЗАГРАНИЧН\w*\s+ПАСПОРТ|ПАСПОРТ\s+ГРАЖДАНИНА\s+РФ\s+ДЛЯ\s+ВЫЕЗДА'),
    'tpl_passport': (id: 'tpl_passport', docType: 'standard', category: 'Личные документы', title: 'Паспорт гражданина РФ', pattern: r'ПАСПОРТ\s+ГРАЖДАНИНА|ПАСПОРТ\s+РФ|ПАСПОРТ'),
    'tpl_driver': (id: 'tpl_driver', docType: 'standard', category: 'Авто', title: 'Водительское удостоверение', pattern: r'ВОДИТЕЛЬСК\w*\s+УДОСТОВЕРЕНИ|ВОДИТЕЛЬСК\w*\s+ПРАВ'),
    'tpl_attestation': (id: 'tpl_attestation', docType: 'standard', category: 'Аттестации', title: 'Удостоверение / аттестация', pattern: r'ПРОТОКОЛ\s+ПРОВЕРКИ\s+ЗНАНИЙ|АТТЕСТАЦИ|УДОСТОВЕРЕНИЕ'),
    'tpl_prescription': (id: 'tpl_prescription', docType: 'prescription', category: 'Предписания', title: 'Предписание', pattern: r'ПРЕДПИСАНИЕ'),
    'tpl_contract': (id: 'tpl_contract', docType: 'standard', category: 'Договоры', title: 'Договор', pattern: r'ДОГОВОР|КОНТРАКТ'),
    'tpl_poa': (id: 'tpl_poa', docType: 'standard', category: 'Личные документы', title: 'Доверенность', pattern: r'ДОВЕРЕННОСТЬ'),
    'tpl_warranty': (id: 'tpl_warranty', docType: 'standard', category: 'Гарантии', title: 'Гарантийный талон', pattern: r'ГАРАНТИЙН\w*\s+ТАЛОН|ГАРАНТИЙН\w*\s+ЧЕК'),
    'tpl_verification': (id: 'tpl_verification', docType: 'recurring', category: 'Поверки и ТО', title: 'Поверка / ТО', pattern: r'ПОВЕРК\w+|СВИДЕТЕЛЬСТВО\s+О\s+ПОВЕРКЕ|ТЕХНИЧЕСК\w*\s+ОСМОТР'),
    'tpl_medical': (id: 'tpl_medical', docType: 'standard', category: 'Медицина', title: 'Медицинская справка', pattern: r'МЕДИЦИНСК\w*\s+СПРАВК|МЕДСПРАВК'),
    'tpl_letter': (id: 'tpl_letter', docType: 'correspondence', category: 'Корреспонденция', title: 'Входящее письмо / запрос', pattern: r'ТРЕБОВАНИЕ|ЗАПРОС|ПРЕДСТАВЛЕНИЕ|ПРЕТЕНЗИ|ИСХОДЯЩЕЕ\s+ПИСЬМО|ВХОДЯЩЕЕ\s+ПИСЬМО'),
  };

  static const _templateTitles = <String, String>{
    'tpl_passport': 'Паспорт РФ',
    'tpl_intl_passport': 'Загранпаспорт',
    'tpl_driver': 'Водительское удостоверение',
    'tpl_osago': 'ОСАГО / КАСКО',
    'tpl_attestation': 'Удостоверение / Аттестация',
    'tpl_prescription': 'Предписание',
    'tpl_letter': 'Входящее письмо',
    'tpl_contract': 'Договор',
    'tpl_poa': 'Доверенность',
    'tpl_warranty': 'Гарантия / Чек',
    'tpl_verification': 'Поверка / ТО',
    'tpl_medical': 'Медсправка',
  };

  static const _docTypeTitles = <String, String>{
    'standard': 'Документ со сроком',
    'correspondence': 'Входящее письмо',
    'prescription': 'Предписание',
    'recurring': 'Периодический регламент',
  };

  ({String id, String docType, String category, String title})? _detectTemplate(String text) {
    final upper = text.toUpperCase().replaceAll('Ё', 'Е');
    for (final entry in _templates.values) {
      if (RegExp(entry.pattern, caseSensitive: false).hasMatch(upper)) {
        return (id: entry.id, docType: entry.docType, category: entry.category, title: entry.title);
      }
    }
    return null;
  }

  String? _detectTitle(String text, ({String id, String docType, String category, String title})? template) {
    if (template == null) return null;
    final lines = text.split('\n').map((l) => l.trim()).where((l) => l.length >= 6).toList();
    for (final line in lines) {
      final cleaned = line.replaceAll(RegExp(r'\s+'), ' ');
      if (RegExp(r'ПРЕДПИСАНИЕ|ОСАГО|СТРАХОВОЙ\s+ПОЛИС|УДОСТОВЕРЕНИЕ|ДОГОВОР|ЗАПРОС|ТРЕБОВАНИЕ|ПАСПОРТ|ДОВЕРЕННОСТЬ|ПОВЕРК', caseSensitive: false).hasMatch(cleaned)) {
        // Keep the heading but trim long tails after a number/date.
        final short = cleaned.length > 110 ? '${cleaned.substring(0, 110).trim()}…' : cleaned;
        return short;
      }
    }
    return template.title;
  }
}
