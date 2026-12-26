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
    this.kpp,
    this.snils,
    this.birthDate,
    this.bik,
    this.bankAccount,
    this.vehiclePlate,
    this.vin,
    this.passportSeriesNumber,
    this.amount,
    this.currency,
    this.vatRate,
    this.vatAmount,
    this.counterparty,
    this.address,
    this.phone,
    this.email,
    this.vehicleModel,
    this.policyNumber,
    this.cadastralNumber,
    this.caseNumber,
    this.periodStart,
    this.periodEnd,
    this.signatory,
    this.suggestedDocType,
    this.suggestedCategory,
    this.suggestedTemplateId,
    this.deadlineMode,
    this.workdaysCount,
    this.calendarDaysCount,
    this.chips = const [],
    this.fieldConfidence = const {},
  });

  final String? title;
  final String? docNumber;
  final DateTime? issueDate;
  final DateTime? dueDate;
  final String? issuer;
  final String? ownerName;
  final String? inn;
  final String? ogrn;
  final String? kpp;
  final String? snils;
  final DateTime? birthDate;
  final String? bik;
  final String? bankAccount;
  final String? vehiclePlate;
  final String? vin;
  final String? passportSeriesNumber;
  final double? amount;
  final String? currency;
  final double? vatRate;
  final double? vatAmount;
  final String? counterparty;
  final String? address;
  final String? phone;
  final String? email;
  final String? vehicleModel;
  final String? policyNumber;
  final String? cadastralNumber;
  final String? caseNumber;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final String? signatory;
  final String? suggestedDocType;
  final String? suggestedCategory;
  final String? suggestedTemplateId;
  final String? deadlineMode;
  final int? workdaysCount;
  final int? calendarDaysCount;
  final List<OcrSuggestionChip> chips;
  final Map<String, double> fieldConfidence;

  bool get isEmpty => chips.isEmpty;

  /// Returns a copy containing only the suggestion fields present in [fields]
  /// (the keys of [OcrSuggestionChip.field] shown in the UI), so operators can
  /// accept or reject individual OCR suggestions.
  OcrSuggestions filterFields(Set<String> fields) {
    bool has(String f) => fields.contains(f);
    T? pick<T>(String f, T? value) => has(f) ? value : null;
    final keepChips = chips
        .where((c) => fields.contains(c.field))
        .toList(growable: false);
    return OcrSuggestions(
      title: pick('title', title),
      docNumber: pick('doc_number', docNumber),
      issueDate: pick('issue_date', issueDate),
      dueDate: pick('due_date', dueDate),
      issuer: pick('issuer', issuer),
      ownerName: pick('owner_name', ownerName),
      inn: pick('inn', inn),
      ogrn: pick('ogrn', ogrn),
      kpp: pick('kpp', kpp),
      snils: pick('snils', snils),
      birthDate: pick('birth_date', birthDate),
      bik: pick('bik', bik),
      bankAccount: pick('bank_account', bankAccount),
      vehiclePlate: pick('vehicle_plate', vehiclePlate),
      vin: pick('vin', vin),
      passportSeriesNumber: pick('passport', passportSeriesNumber),
      amount: pick('estimated_cost', amount),
      currency: has('estimated_cost') || has('vat_amount') ? currency : null,
      vatRate: pick('vat_rate', vatRate),
      vatAmount: pick('vat_amount', vatAmount),
      counterparty: pick('counterparty', counterparty),
      address: pick('address', address),
      phone: pick('phone', phone),
      email: pick('email', email),
      vehicleModel: pick('vehicle_model', vehicleModel),
      policyNumber: pick('policy_number', policyNumber),
      cadastralNumber: pick('cadastral_number', cadastralNumber),
      caseNumber: pick('case_number', caseNumber),
      periodStart: pick('period', periodStart),
      periodEnd: pick('period', periodEnd),
      signatory: pick('signatory', signatory),
      suggestedDocType: pick('doc_type', suggestedDocType),
      suggestedCategory: pick('category', suggestedCategory),
      suggestedTemplateId: pick('template', suggestedTemplateId),
      deadlineMode: pick('deadline_mode', deadlineMode),
      workdaysCount: pick('deadline_mode', workdaysCount),
      calendarDaysCount: pick('deadline_mode', calendarDaysCount),
      chips: keepChips,
      fieldConfidence: {
        for (final e in fieldConfidence.entries)
          if (fields.contains(e.key)) e.key: e.value,
      },
    );
  }
}

/// Deterministic offline extractor of document requisites from OCR text.
/// It never overwrites operator-entered values: the UI offers clickable chips.
class OcrFieldParser {
  OcrFieldParser({WorkdayCalculator? calendar})
    : calendar = calendar ?? WorkdayCalculator.empty();

  final WorkdayCalculator calendar;

  // Date token: 12.02.2026, 12.02.26, «12» февраля 2026, 12 февраля 2026 г.
  static const String _date =
      r'(?:«?\s*(\d{1,2})\s*[»"”]?\s+(января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря)\s+(\d{4})(?:\s*г\.?)?|(\d{1,2})[./\-](\d{1,2})[./\-](\d{4}|\d{2}))';

  static final RegExp _duePatterns = RegExp(
    '(?:'
    '(?:действител[а-яё]+|срок\\s+действия|годен|годна|годно)\\s*(?:[^\\n.]{0,30}?)?\\s*(?:до|по)\\s*:?\\s*$_date'
    '|(?:исполнить|устранить|ответить|представить|направить|оплатить|обеспечить|провести|завершить|направить\\s+ответ)'
    '(?:\\s+[^\\n.]{0,70}?)?\\s*(?:в\\s+срок\\s+)?(?:до|по|не\\s+позднее)\\s*:?\\s*$_date'
    '|(?:срок\\s+(?:исполнения|устранения|ответа|представления|проверки|действия)[^\\n.]{0,45}?)\\s*(?:истекает\\s*)?(?:до|по|не\\s+позднее)\\s*:?\\s*$_date'
    '|(?:не\\s+позднее|не\\s+позже)\\s*:?\\s*$_date'
    '|(?:срок[^\\n.]{0,50}?)\\s+(?:до|по|не\\s+позднее)\\s*:?\\s*$_date'
    '|(?:срок(?:\\s+(?:исполнения|устранения|ответа|представления|проверки|действия|оплаты))?)\\s*[:\\-—]\\s*$_date'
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

  static final RegExp _birthPatterns = RegExp(
    '(?:дата\\s+рождения|родился|родилась|д\\.\\s*р\\.)\\s*[:\\-—]?\\s*$_date',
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
    r'(?:^|\n)\s*(?:выдан[ао]?|кем\s+выдан[ао]?|орган(?:\s+надзора|\s+выдавший|\s+регистрации)?|регистрирующий\s+орган|налоговый\s+орган|отправитель|контрагент|банк|медорганизация|нотариус|страховая(?:\s+компания)?|подразделение|работодатель|арендодатель|арендатор|поставщик|исполнитель|подрядчик|продавец|покупатель|заказчик|собственник|наниматель|наймодатель)\s*[:\-—]\s*([^\n]{3,140})',
    caseSensitive: false,
  );

  static final RegExp _owner = RegExp(
    r'(?:^|\n|\s)(?:владелец(?:\s+тс)?|на\s+имя|сотрудник|работник|объект(?:\s+проверки)?|ответственный|застрахованное\s+лицо|застрахователь|заёмщик|заемщик|налогоплательщик|получатель|адресат|водитель|ФИО)\s*[:\-—]?\s*([А-ЯЁA-Z][^\n,;]{2,70})',
    caseSensitive: false,
  );

  /// `123456...` allowing optional single spaces/tabs between digits (OCR
  /// often splits long numbers into groups: «7707 083 893»).
  static String _spacedDigits(int length) => '(?:\\d[ \\t]?){${length - 1}}\\d';

  static final RegExp _innPattern = RegExp(
    'ИНН\\s*[:\\s№]*(${_spacedDigits(12)}|${_spacedDigits(10)})(?![ \\t]?\\d)',
    caseSensitive: false,
  );

  static final RegExp _ogrnPattern = RegExp(
    '(?:ОГРНИП|ОГРН)\\s*[:\\s№]*(${_spacedDigits(15)}|${_spacedDigits(13)})(?![ \\t]?\\d)',
    caseSensitive: false,
  );

  static final RegExp _kppPattern = RegExp(
    r'КПП\s*[:\s№]*(\d{4}[А-ЯЁA-Z0-9]{2}\d{3})(?![А-ЯЁA-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _snilsLabeledPattern = RegExp(
    r'СНИЛС\s*[:\s№]*(\d{3}[\s\-]?\d{3}[\s\-]?\d{3}[\s\-]?\d{2})(?!\d)',
    caseSensitive: false,
  );

  static final RegExp _snilsBarePattern = RegExp(
    r'(?<![\d\-])(\d{3}-\d{3}-\d{3}\s+\d{2})(?!\d)',
    caseSensitive: false,
  );

  static final RegExp _bikPattern = RegExp(
    'БИК\\s*[:\\s№]*(${_spacedDigits(9)})(?![ \\t]?\\d)',
    caseSensitive: false,
  );

  static final RegExp _bankAccountPattern = RegExp(
    '(?:расч[её]тн\\w*\\s+сч[её]т|р\\s*/\\s*с|сч[её]т)\\s*[:\\s№]*(${_spacedDigits(20)})(?![ \\t]?\\d)',
    caseSensitive: false,
  );

  static final RegExp _vinPattern = RegExp(
    r'VIN\s*[:\s№]*([A-HJ-NPR-Z0-9]{17})(?![A-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _platePattern = RegExp(
    r'(?:^|[^А-ЯЁA-Z0-9])([АВЕКМНОРСТУХABEKMHOPCTYX]\d{3}[АВЕКМНОРСТУХABEKMHOPCTYX]{2}\s?\d{2,3})(?![А-ЯЁA-Z0-9])',
    caseSensitive: false,
  );

  static final RegExp _passportPattern = RegExp(
    r'(?:серия\s*)?(\d{2}\s?\d{2})\s*(?:№|N|номер)\s*(\d{6})(?!\d)',
    caseSensitive: false,
  );

  static final RegExp _passportBarePattern = RegExp(
    r'(\d{2}\s?\d{2})\s*[№N]\s*(\d{6})(?!\d)',
    caseSensitive: false,
  );

  /// Main document number after a familiar document noun ("Приказ № ...").
  /// Falls back to the first bare "№ ..." when no labeled match exists.
  static final RegExp _docNumberLabeled = RegExp(
    r'(?:приказ|распоряжение|постановление|предписание|представление|требование|решение|определение|договор|контракт|соглашение|полис|свидетельство|удостоверение|справка|заключение|акт|протокол|план|отч[её]т|уведомление|запрос|письмо|расписка|доверенность)(?:[^\n№]{0,45}?)?\s*(?:№|N|номер)\s*([А-ЯЁA-Z0-9][А-ЯЁA-Z0-9\-\/\.]{0,32})',
    caseSensitive: false,
  );

  static final RegExp _counterpartyLabel = RegExp(
    r'(?:^|\n|\s)(?:контрагент|поставщик|исполнитель|подрядчик|продавец|покупатель|заказчик|арендодатель|арендатор|страховщик|страхователь|перевозчик|экспедитор|получатель\s+средств)\s*[:\-—]\s*([^\n;]{2,140})',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _legalFormLine = RegExp(
    r'(?:^|\n)[ \t]*((?:ООО|АО|ПАО|ЗАО|ОАО|ИП|ГБУ|ГКУ|МБУ|МКУ|ФГБУ|ФГКУ|ФГУП|ГУП|МУП|НКО|ТСЖ|ТСН|СНТ|ПК)\s+[«"„]?[^\n]{2,110})',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _issuerHeader = RegExp(
    r'(?:^|\n)[ \t]*((?:УФСБ|УМВД|ГУ\s+МВД|ГУ\s+МЧС|ГУ\s+МЧС\s+России|МЧС|МВД|ФСБ|ФНС|ФТС|Роспотребнадзор|Ространснадзор|Росприроднадзор|Роструд|Росреестр|Росимущество|ФАС|Следственный\s+комитет|Управление|Министерство|Департамент|Инспекция|Администрация|Прокуратура|Суд|Фонд|ГБУ|ГКУ|МБУ|ФГБУ|ГУП|МУП|Отделение|ГИБДД|Госавтоинспекция)[^\n]{2,130})',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _addressPattern = RegExp(
    r'(?:^|\n|\s)(?:адрес(?:\s+объекта)?|место\s+нахождения|место\s+жительства|место\s+регистрации|местоположение|объект\s+расположен)\s*[:\-—]?\s*([^\n;]{5,180})',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _phonePattern = RegExp(
    r'(?<![\d])(?:\+7|8)[\s\-]*\(?(\d{3})\)?[\s\-]*(\d{3})[\s\-]*(\d{2})[\s\-]*(\d{2})(?!\d)',
  );

  static final RegExp _emailPattern = RegExp(
    r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}',
  );

  static final RegExp _vehicleModelPattern = RegExp(
    r'(?:^|\n|\s)(?:марка(?:\s+и\s+модель)?(?:\s+ТС)?|модель(?:\s+ТС)?|тип\s+ТС|транспортное\s+средство)\s*[:\-—]\s*([^\n,;]{2,70})',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _policyPattern = RegExp(
    r'(?:полис|страхов(?:ой|ая)\s+полис)(?:\s+(?:ОСАГО|КАСКО|ОМС|ДМС|страхования))?(?:\s+серия)?\s*([А-ЯЁA-Z]{2,4})?\s*(?:№|N|номер)?\s*(\d{5,12})(?!\d)',
    caseSensitive: false,
  );

  static final RegExp _cadastralPattern = RegExp(
    r'\b(\d{2}:\d{2}:\d{6,7}:\d{1,4})\b',
  );

  static final RegExp _caseNumberPattern = RegExp(
    r'(?:дело|материал|производство|административное\s+дело)\s*№\s*([А-ЯЁA-Z0-9\-\/\.]{1,32})',
    caseSensitive: false,
  );

  static final RegExp _periodPattern = RegExp(
    '(?:за\\s+период|период\\s+(?:с|работы|оказания\\s+услуг|поставки)|срок\\s+(?:оказания\\s+услуг|выполнения\\s+работ|поставки|аренды|действия|обучения)|в\\s+период)\\s*[:\\-—]?\\s*(?:с\\s*)?$_date\\s*(?:по|до|[-—])\\s*$_date',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _signatoryPattern = RegExp(
    r'(?:^|\n)[ \t]*(?:генеральный\s+директор|директор|начальник|руководитель|глава|председатель|и\.?\s*о\.?\s+директора|подписант)\s*[:\-—]?\s*([А-ЯЁ][а-яё\-]+(?:\s+[А-ЯЁ][а-яё\-]+){1,2}|[А-ЯЁ][а-яё\-]+\s+[А-ЯЁ]\.\s?[А-ЯЁ]?\.?)',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _citizenOwnerPattern = RegExp(
    r'(?:граждан(?:ин[ау]?|к[аиу]?)|гр\.|г-н|г-жа)\s+([А-ЯЁ][а-яё\-]+\s+[А-ЯЁ][а-яё\-]+(?:\s+[А-ЯЁ][а-яё\-]+)?|[А-ЯЁ][а-яё\-]+\s+[А-ЯЁ]\.\s?[А-ЯЁ]?\.?)',
    caseSensitive: false,
  );

  static final RegExp _standaloneDate = RegExp(_date, caseSensitive: false);

  static const String _amountToken =
      r'(?:\d{1,3}(?:[ \u00A0\u202F]\d{3})+(?:[.,]\d{1,2})?|\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d{1,12}(?:[.,]\d{1,2})?)(?!\d|[.,]\d)';
  static const String _currencyToken =
      r'(?:₽|руб(?:\.|лей|ля|ль)?|rub|rur|₸|тенге|kzt|\$|usd|долл(?:\.|аров|ар|\.)?|€|eur|евро|¥|cny|юан(?:ей|ь)?|byn|бел\.?\s*руб(?:\.|лей|ля)?)';

  static final RegExp _amountKeyword = RegExp(
    r'(?:сумм[аыуе]|стоимост[ьи]|цен[аы]|итого|всего|к\s+оплате|к\s+уплате|штраф[а-яё]*|неустойк[а-яё]*|задолженност[а-яё]*|обеспечени[ея]|задаток|залог|тариф[а-яё]*|оклад[а-яё]*|компенсаци[а-яё]*|ущерб[а-яё]*|убытк[а-яё]*|пошлин[а-яё]*|платеж[а-яё]*|платёж[а-яё]*)(?![а-яё])(?:[^0-9\n]{0,45}?)(?:([$€¥₽])\s*)?(' +
        _amountToken +
        r')\s*(' +
        _currencyToken +
        r')?',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _amountWithSuffix = RegExp(
    r'(?<![\d.,])(' + _amountToken + r')\s*(' + _currencyToken + r')',
    caseSensitive: false,
  );

  static final RegExp _amountWithPrefix = RegExp(
    r'(?<![\d.,])([$€¥₽])\s*(' + _amountToken + r')',
    caseSensitive: false,
  );

  static final RegExp _vatLabel = RegExp(r'НДС', caseSensitive: false);
  static final RegExp _vatRatePattern = RegExp(
    r'НДС\s*(?:по\s+ставке\s*)?\(?(\d{1,2})\s*%',
    caseSensitive: false,
  );
  static final RegExp _vatAmountInTail = RegExp(
    r'(?<![\d.,])(' + _amountToken + r')\s*(?:₽|руб(?:\.|лей|ля|ль)?|rub|rur|\$|usd|долл(?:\.|аров|ар)?|€|eur|евро|₸|тенге|kzt)',
    caseSensitive: false,
  );

  /// Digits-only normalization for checksum validation.
  static String digitsOnly(String? raw) =>
      (raw ?? '').replaceAll(RegExp(r'\D'), '');

  /// Russian INN checksum (10-digit legal entity or 12-digit individual).
  static bool isValidInn(String? raw) {
    final digits = digitsOnly(raw);
    if (digits.length != 10 && digits.length != 12) return false;
    final nums = digits.codeUnits.map((c) => c - 48).toList();
    int check(List<int> weights, int length) {
      var sum = 0;
      for (var i = 0; i < length; i++) {
        sum += nums[i] * weights[i];
      }
      return (sum % 11) % 10;
    }

    if (nums.length == 10) {
      return check(const [2, 4, 10, 3, 5, 9, 4, 6, 8], 9) == nums[9];
    }
    final d11 = check(const [7, 2, 4, 10, 3, 5, 9, 4, 6, 8], 10);
    final d12 = check(const [3, 7, 2, 4, 10, 3, 5, 9, 4, 6, 8], 11);
    return d11 == nums[10] && d12 == nums[11];
  }

  /// Russian OGRN (13 digits) / OGRNIP (15 digits) control digit.
  static bool isValidOgrn(String? raw) {
    final digits = digitsOnly(raw);
    if (digits.length != 13 && digits.length != 15) return false;
    final mod = digits.length == 13 ? 11 : 13;
    var rem = 0;
    for (var i = 0; i < digits.length - 1; i++) {
      rem = (rem * 10 + (digits.codeUnitAt(i) - 48)) % mod;
    }
    return (rem % 10) == (digits.codeUnitAt(digits.length - 1) - 48);
  }

  /// SNILS checksum: 9 base digits + 2 control digits.
  static bool isValidSnils(String? raw) {
    final digits = digitsOnly(raw);
    if (digits.length != 11) return false;
    var sum = 0;
    for (var i = 0; i < 9; i++) {
      sum += (digits.codeUnitAt(i) - 48) * (9 - i);
    }
    if (sum > 101) sum %= 101;
    if (sum == 100 || sum == 101) sum = 0;
    final control = int.parse(digits.substring(9));
    return sum == control;
  }

  static String formatSnils(String raw) {
    final d = digitsOnly(raw);
    if (d.length != 11) return raw.trim();
    return '${d.substring(0, 3)}-${d.substring(3, 6)}-${d.substring(6, 9)} ${d.substring(9)}';
  }

  static bool isValidKpp(String? raw) =>
      RegExp(r'^\d{4}[А-ЯЁA-Z0-9]{2}\d{3}$')
          .hasMatch((raw ?? '').trim().toUpperCase());

  static bool isValidBik(String? raw) =>
      RegExp(r'^04\d{7}$').hasMatch(digitsOnly(raw));

  static bool isValidBankAccount(String? raw) =>
      RegExp(r'^\d{20}$').hasMatch(digitsOnly(raw));

  /// VIN format (17 chars, excluding I/O/Q; checksum varies by market and is
  /// not enforced so imported vehicles with alternative check digits pass).
  static bool isValidVin(String? raw) =>
      RegExp(r'^[A-HJ-NPR-Z0-9]{17}$')
          .hasMatch((raw ?? '').trim().toUpperCase());

  OcrSuggestions parse(String rawText, {DateTime? today}) {
    final text = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final normalized = text.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
    if (normalized.isEmpty) return const OcrSuggestions();

    final today0 = today ?? DateTime.now();
    final docNumber = _findDocNumber(normalized);
    final birthDate = _findBirthDate(normalized, today0);
    final issueDate =
        _findIssueDate(normalized, today0) ??
        _findHeaderDate(normalized, today0, birthDate: birthDate);
    final dueDate = _findDueDate(normalized, today0);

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
    if (computedDue == null &&
        issueDate != null &&
        (workdays != null || calendarDays != null)) {
      computedDue = deadlineMode == 'workdays'
          ? calendar.addWorkdays(issueDate, workdays!)
          : addCalendarDays(issueDate, calendarDays!);
    }

    final labeledIssuer = _cleanEntity(_firstGroup(_issuer, normalized));
    final issuer = labeledIssuer ?? _detectHeaderIssuer(normalized);
    final labeledOwner = _cleanField(_firstGroup(_owner, normalized));
    final citizenOwner = _cleanField(
      _firstGroup(_citizenOwnerPattern, normalized),
    );
    final owner = labeledOwner ?? citizenOwner;
    final inn = _firstValid(
      _innPattern,
      normalized,
      isValidInn,
      transform: digitsOnly,
    );
    final ogrn = _firstValid(
      _ogrnPattern,
      normalized,
      isValidOgrn,
      transform: digitsOnly,
    );
    final kppRaw = _firstGroup(_kppPattern, normalized);
    final kpp = kppRaw == null ? null : kppRaw.toUpperCase();
    final snils =
        _firstValid(
          _snilsLabeledPattern,
          normalized,
          isValidSnils,
          transform: formatSnils,
        ) ??
        _firstValid(
          _snilsBarePattern,
          normalized,
          isValidSnils,
          transform: formatSnils,
        );
    final bik = _firstValid(
      _bikPattern,
      normalized,
      isValidBik,
      transform: digitsOnly,
    );
    final bankAccount = _firstValid(
      _bankAccountPattern,
      normalized,
      isValidBankAccount,
      transform: digitsOnly,
    );
    final vin = _firstValid(
      _vinPattern,
      normalized,
      isValidVin,
      transform: (v) => v.toUpperCase(),
    );
    final plate = _platePattern
        .firstMatch(normalized)
        ?.group(1)
        ?.replaceAll(RegExp(r'\s+'), '')
        .toUpperCase();
    final passport =
        _passportPattern.firstMatch(normalized) ??
        _passportBarePattern.firstMatch(normalized);
    final passportSeriesNumber = passport == null
        ? null
        : '${passport.group(1)!.replaceAll(' ', '')} ${passport.group(2)}';

    final amountInfo = _findAmount(normalized);
    final vatInfo = _findVat(normalized);
    final counterparty =
        _cleanEntity(_firstGroup(_counterpartyLabel, normalized)) ??
        _detectLegalForm(normalized);
    final address = _sanitizeLine(
      _firstGroup(_addressPattern, normalized),
      maxLen: 180,
    );
    final phone = _findPhone(normalized);
    final email = _findEmail(normalized);
    final vehicleModel = _sanitizeLine(
      _firstGroup(_vehicleModelPattern, normalized),
      maxLen: 60,
    );
    final policyNumber = _findPolicyNumber(normalized);
    final cadastralNumber = _cadastralPattern.firstMatch(normalized)?.group(1);
    final caseNumber = _sanitizeLine(
      _caseNumberPattern.firstMatch(normalized)?.group(1),
      maxLen: 40,
    );
    final period = _findPeriod(normalized, today0);
    final signatory = _findSignatory(normalized);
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
      kpp: kpp,
      snils: snils,
      birthDate: birthDate,
      bik: bik,
      bankAccount: bankAccount,
      vehiclePlate: plate,
      vin: vin,
      passportSeriesNumber: passportSeriesNumber,
      amount: amountInfo?.amount,
      currency: amountInfo?.currency,
      vatRate: vatInfo.rate,
      vatAmount: vatInfo.amount,
      counterparty: counterparty,
      address: address,
      phone: phone,
      email: email,
      vehicleModel: vehicleModel,
      policyNumber: policyNumber,
      cadastralNumber: cadastralNumber,
      caseNumber: caseNumber,
      periodStart: period?.start,
      periodEnd: period?.end,
      signatory: signatory,
      suggestedDocType: template?.docType,
      suggestedCategory: template?.category,
      suggestedTemplateId: template?.id,
      deadlineMode: deadlineMode,
      workdaysCount: workdays,
      calendarDaysCount: calendarDays,
    );
    return _withChips(suggestions);
  }

  /// Parses a human-formatted money token ("1 234 567,89", "1,250.00",
  /// "100.000") into a number. Returns null for malformed/zero values.
  static double? parseAmount(String? raw) {
    var s = (raw ?? '').replaceAll(RegExp(r'[\s\u00A0\u202F]'), '');
    if (s.isEmpty) return null;
    if (s.contains(',') && s.contains('.')) {
      if (s.lastIndexOf(',') > s.lastIndexOf('.')) {
        s = s.replaceAll('.', '').replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    } else if (s.contains(',')) {
      final parts = s.split(',');
      if (parts.length == 2 && parts[1].isNotEmpty && parts[1].length <= 2) {
        s = '${parts[0]}.${parts[1]}';
      } else {
        s = s.replaceAll(',', '');
      }
    } else if (s.contains('.')) {
      final parts = s.split('.');
      if (parts.length > 2) {
        s = parts.join();
      } else if (parts[1].length == 3 &&
          parts[0].isNotEmpty &&
          parts[0] != '0') {
        s = parts.join();
      }
    }
    final v = double.tryParse(s);
    if (v == null || !v.isFinite || v < 0 || v > 1e12) return null;
    return v;
  }

  static String currencySymbol(String? code) => switch (code) {
    'USD' => r'$',
    'EUR' => '€',
    'KZT' => '₸',
    'CNY' => '¥',
    'BYN' => 'Br',
    _ => '₽',
  };

  static String formatMoney(double amount, [String? currency]) {
    final abs = amount.abs();
    final fixed = abs == abs.roundToDouble()
        ? abs.round().toString()
        : abs.toStringAsFixed(2);
    final parts = fixed.split('.');
    final intPart = parts[0];
    final buf = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(' ');
      buf.write(intPart[i]);
    }
    if (parts.length > 1) buf.write(',${parts[1]}');
    final sign = amount < 0 ? '−' : '';
    return '$sign$buf ${currencySymbol(currency)}';
  }

  /// Returns the first match accepted by [validator], optionally formatted.
  /// Numbers with broken checksums (typos/OCR noise) are skipped instead of
  /// being offered as ready-to-apply suggestions.
  String? _firstValid(
    RegExp pattern,
    String text,
    bool Function(String) validator, {
    String Function(String)? transform,
  }) {
    for (final m in pattern.allMatches(text)) {
      final raw = m.group(1);
      if (raw == null || raw.trim().isEmpty) continue;
      if (!validator(raw)) continue;
      return transform == null ? raw : transform(raw);
    }
    return null;
  }

  DateTime? _findBirthDate(String text, DateTime today) {
    for (final m in _birthPatterns.allMatches(text)) {
      final d = _dateFromJoin(m, 1, today);
      if (d != null) return d;
    }
    final suffix = RegExp(
      '$_date\\s*,?\\s*г\\.?\\s*р\\.?',
      caseSensitive: false,
      multiLine: true,
    );
    for (final m in suffix.allMatches(text)) {
      final d = _dateFromJoin(m, 1, today);
      if (d != null) return d;
    }
    return null;
  }

  OcrSuggestions _withChips(OcrSuggestions s) {
    final chips = <OcrSuggestionChip>[];
    void add(String field, String label, Object? value, {bool isDate = false}) {
      if (value == null) return;
      chips.add(
        OcrSuggestionChip(
          field: field,
          label: label,
          value: value,
          displayValue: isDate && value is DateTime
              ? formatDate(value)
              : value.toString(),
          isDate: isDate,
        ),
      );
    }

    add('title', 'Название', s.title);
    add('doc_number', '№ документа', s.docNumber);
    if (s.caseNumber != null) {
      add('case_number', 'Номер дела', s.caseNumber);
    }
    add('issue_date', 'Дата выдачи / получения', s.issueDate, isDate: true);
    add('due_date', 'Срок / дедлайн', s.dueDate, isDate: true);
    if (s.workdaysCount != null)
      add(
        'deadline_mode',
        'Срок ответа',
        '${s.workdaysCount} раб. дн.',
        isDate: false,
      );
    if (s.calendarDaysCount != null && s.dueDate == null) {
      add('deadline_mode', 'Срок ответа', '${s.calendarDaysCount} кал. дн.');
    }
    add('issuer', 'Орган / контрагент', s.issuer);
    add('counterparty', 'Контрагент', s.counterparty);
    add('owner_name', 'Владелец', s.ownerName);
    add('signatory', 'Подписант', s.signatory);
    add('inn', 'ИНН', s.inn);
    add('ogrn', 'ОГРН', s.ogrn);
    add('kpp', 'КПП', s.kpp);
    add('snils', 'СНИЛС', s.snils);
    add('birth_date', 'Дата рождения', s.birthDate, isDate: true);
    add('bik', 'БИК', s.bik);
    add('bank_account', 'Расчётный счёт', s.bankAccount);
    add('vehicle_plate', 'Госномер', s.vehiclePlate);
    add('vin', 'VIN', s.vin);
    add('passport', 'Серия и номер', s.passportSeriesNumber);
    add('vehicle_model', 'Марка / модель ТС', s.vehicleModel);
    add('policy_number', 'Полис', s.policyNumber);
    add('cadastral_number', 'Кадастровый номер', s.cadastralNumber);
    add('address', 'Адрес', s.address);
    add('phone', 'Телефон', s.phone);
    add('email', 'E-mail', s.email);
    if (s.periodStart != null || s.periodEnd != null) {
      final start = s.periodStart == null ? '…' : formatDate(s.periodStart!);
      final end = s.periodEnd == null ? '…' : formatDate(s.periodEnd!);
      add('period', 'Период', '$start — $end');
    }
    if (s.amount != null) {
      chips.add(
        OcrSuggestionChip(
          field: 'estimated_cost',
          label: 'Сумма',
          value: s.amount!,
          displayValue: formatMoney(s.amount!, s.currency),
        ),
      );
    }
    if (s.vatRate != null) {
      final rate = s.vatRate!;
      final label = rate == rate.roundToDouble()
          ? '${rate.round()}%'
          : '${rate.toStringAsFixed(1)}%';
      add('vat_rate', 'НДС', label);
    }
    if (s.vatAmount != null) {
      chips.add(
        OcrSuggestionChip(
          field: 'vat_amount',
          label: 'Сумма НДС',
          value: s.vatAmount!,
          displayValue: formatMoney(s.vatAmount!, s.currency),
        ),
      );
    }
    add('category', 'Категория', s.suggestedCategory);
    if (s.suggestedTemplateId != null) {
      add(
        'template',
        'Шаблон',
        _templateTitles[s.suggestedTemplateId] ?? s.suggestedTemplateId!,
      );
      add(
        'doc_type',
        'Тип карточки',
        _docTypeTitles[s.suggestedDocType] ?? s.suggestedDocType!,
      );
    }
    final confidence = <String, double>{};
    for (final chip in chips) {
      confidence[chip.field] = switch (chip.field) {
        'inn' || 'ogrn' || 'kpp' || 'snils' || 'bik' || 'bank_account' => 0.96,
        'vin' || 'vehicle_plate' || 'cadastral_number' => 0.92,
        'email' || 'phone' => 0.90,
        'doc_number' || 'issue_date' || 'due_date' => 0.85,
        'estimated_cost' || 'vat_amount' || 'vat_rate' => 0.88,
        'template' || 'doc_type' => 0.84,
        _ => 0.72,
      };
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
      kpp: s.kpp,
      snils: s.snils,
      birthDate: s.birthDate,
      bik: s.bik,
      bankAccount: s.bankAccount,
      vehiclePlate: s.vehiclePlate,
      vin: s.vin,
      passportSeriesNumber: s.passportSeriesNumber,
      amount: s.amount,
      currency: s.currency,
      vatRate: s.vatRate,
      vatAmount: s.vatAmount,
      counterparty: s.counterparty,
      address: s.address,
      phone: s.phone,
      email: s.email,
      vehicleModel: s.vehicleModel,
      policyNumber: s.policyNumber,
      cadastralNumber: s.cadastralNumber,
      caseNumber: s.caseNumber,
      periodStart: s.periodStart,
      periodEnd: s.periodEnd,
      signatory: s.signatory,
      suggestedDocType: s.suggestedDocType,
      suggestedCategory: s.suggestedCategory,
      suggestedTemplateId: s.suggestedTemplateId,
      deadlineMode: s.deadlineMode,
      workdaysCount: s.workdaysCount,
      calendarDaysCount: s.calendarDaysCount,
      chips: chips,
      fieldConfidence: confidence,
    );
  }

  String? _findDocNumber(String text) {
    final labeled = _docNumberLabeled.firstMatch(text);
    if (labeled != null) {
      final n = labeled
          .group(1)!
          .replaceAll(RegExp(r'^[\s.:\-—]+'), '')
          .replaceAll(RegExp(r'[.\-/,]+$'), '');
      if (n.isNotEmpty) return n;
    }
    final m = _docNumber.firstMatch(text);
    if (m == null) return null;
    return m.group(1)!.replaceAll(RegExp(r'[.\-/,]+$'), '');
  }

  String? _detectHeaderIssuer(String text) {
    final top = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(12)
        .join('\n');
    for (final m in _issuerHeader.allMatches(top)) {
      final line = _sanitizeLine(m.group(1), maxLen: 130);
      if (line == null) continue;
      final low = line.toLowerCase();
      if (low.contains('@') ||
          low.contains('http') ||
          low.contains('тел.') ||
          low.contains('телефон') ||
          low.contains('адрес') ||
          low.contains('ул.')) {
        continue;
      }
      return line;
    }
    return null;
  }

  String? _detectLegalForm(String text) {
    final top = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(12)
        .join('\n');
    for (final m in _legalFormLine.allMatches(top)) {
      final line = _cleanEntity(m.group(1));
      if (line != null) return line;
    }
    return null;
  }

  String? _cleanEntity(String? raw) {
    if (raw == null) return null;
    var s = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(
          RegExp(
            r',?\s*(?:ИНН|КПП|ОГРН|ОГРНИП|БИК|р/?с)\b.*$',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    s = s.replaceAll(RegExp(r'^[:\-—\s]+'), '');
    s = s.replaceAll(RegExp(r'[.,;:]+$'), '').trim();
    if (s.length < 2) return null;
    if (s.length > 120) s = '${s.substring(0, 120).trim()}…';
    return s;
  }

  String? _sanitizeLine(String? raw, {int maxLen = 120}) {
    if (raw == null) return null;
    var s = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    s = s.replaceAll(RegExp(r'^[:\-—\s]+'), '');
    s = s.replaceAll(RegExp(r'[.,;:]+$'), '').trim();
    if (s.length < 2) return null;
    if (s.length > maxLen) s = '${s.substring(0, maxLen).trim()}…';
    return s;
  }

  String? _findPhone(String text) {
    for (final m in _phonePattern.allMatches(text)) {
      final area = m.group(1)!;
      final first = m.group(2)!;
      final second = m.group(3)!;
      final third = m.group(4)!;
      if (area == '000' || area.startsWith('0')) continue;
      return '+7 ($area) $first-$second-$third';
    }
    return null;
  }

  String? _findEmail(String text) {
    final m = _emailPattern.firstMatch(text);
    if (m == null) return null;
    final addr = m.group(0)!.replaceAll(RegExp(r'[.,;:]+$'), '');
    if (addr.length > 120) return null;
    return addr.toLowerCase();
  }

  String? _findPolicyNumber(String text) {
    for (final m in _policyPattern.allMatches(text)) {
      final digits = m.group(2)!;
      if (digits.length < 5) continue;
      final series = m.group(1);
      if (series != null && series.isNotEmpty) {
        return '${series.toUpperCase()} № $digits';
      }
      return digits;
    }
    return null;
  }

  ({DateTime? start, DateTime? end})? _findPeriod(String text, DateTime today) {
    for (final m in _periodPattern.allMatches(text)) {
      final start = _dateFromJoin(m, 1, today);
      final end = _dateFromJoin(m, 7, today);
      if (start != null && end != null) return (start: start, end: end);
    }
    return null;
  }

  String? _findSignatory(String text) {
    String? result;
    for (final m in _signatoryPattern.allMatches(text)) {
      final v = m.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (v.length >= 3 && v.length <= 80) result = v;
    }
    return result;
  }

  String? _currencyFromPrefix(String? prefix) => switch (prefix) {
    r'$' => 'USD',
    '€' => 'EUR',
    '¥' => 'CNY',
    '₽' => 'RUB',
    _ => null,
  };

  String? _currencyFromToken(String? token) {
    final t = (token ?? '').toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (t.isEmpty) return null;
    if (t.contains('byn') || t.contains('бел')) return 'BYN';
    if (t.contains('usd') || t.contains('долл') || t.contains(r'$')) {
      return 'USD';
    }
    if (t.contains('eur') || t.contains('евро') || t.contains('€'))
      return 'EUR';
    if (t.contains('kzt') || t.contains('тенге') || t.contains('₸')) {
      return 'KZT';
    }
    if (t.contains('cny') || t.contains('юан') || t.contains('¥')) return 'CNY';
    if (t.contains('rub') ||
        t.contains('rur') ||
        t.contains('руб') ||
        t.contains('₽')) {
      return 'RUB';
    }
    return null;
  }

  bool _percentAfter(String text, int end) {
    var i = end;
    while (i < text.length && (text[i] == ' ' || text[i] == '\t')) {
      i++;
    }
    return i < text.length && text[i] == '%';
  }

  bool _isVatAmountContext(String text, int start) {
    final from = start > 45 ? start - 45 : 0;
    final ctx = text.substring(from, start);
    final idx = ctx.toLowerCase().lastIndexOf('ндс');
    if (idx < 0) return false;
    final between = ctx.substring(idx + 3);
    // «НДС 20%. Итого 120 000 руб.» — the amount belongs to «Итого», not VAT.
    if (RegExp(
      r'итого|всего|цена|стоимост|сумм|к\s+оплате',
      caseSensitive: false,
    ).hasMatch(between)) {
      return false;
    }
    final before = ctx.substring(0, idx);
    // «Цена с НДС 120 000» / «Стоимость без НДС 100 000» — the number is the
    // main price, not the VAT amount.
    if (RegExp(
      r'(?:^|[\s(])(?:с|со|без|включая|плюс|учитыва\w*|с\s+уч[её]том)\s*$',
      caseSensitive: false,
    ).hasMatch(before)) {
      return false;
    }
    return true;
  }

  String _tailUntilBoundary(String text, int start, int maxLength) {
    final limit = start + maxLength < text.length
        ? start + maxLength
        : text.length;
    final segment = text.substring(start, limit);
    final boundary = RegExp(r'\n|[.;]\s').firstMatch(segment);
    return boundary == null ? segment : segment.substring(0, boundary.start);
  }

  ({double? amount, String? currency})? _findAmount(String text) {
    for (final m in _amountKeyword.allMatches(text)) {
      final whole = m.group(0)!;
      final rawNumber = m.group(2)!;
      final relative = whole.lastIndexOf(rawNumber);
      final prefix = relative <= 0 ? whole : whole.substring(0, relative);
      final hasVat = RegExp(
        r'НДС|налог\s+на\s+добавленную',
        caseSensitive: false,
      ).hasMatch(prefix);
      final vatIncludedPrice = RegExp(
        r'(?:^|[^А-Яа-яЁё])(?:с|со|без|включая|плюс|учитыва\w*)\s+(?:уч[её]том\s+)?НДС',
        caseSensitive: false,
      ).hasMatch(prefix);
      if (hasVat && !vatIncludedPrice) continue;
      if (_percentAfter(text, m.end)) continue;
      final raw = m.group(2)!;
      final amount = parseAmount(raw);
      if (amount == null || amount <= 0) continue;
      var currency =
          _currencyFromPrefix(m.group(1)) ?? _currencyFromToken(m.group(3));
      final hasGrouping = RegExp(r'[\s\u00A0\u202F.,]').hasMatch(raw);
      final low = whole.toLowerCase();
      final isTotal = RegExp(
        r'итого|всего',
        caseSensitive: false,
      ).hasMatch(low);
      if (isTotal && currency == null && !hasGrouping && amount < 1000) {
        continue;
      }
      if (currency == null && !hasGrouping && amount < 50) {
        if (!RegExp(
          r'сумм|стоимост|цен|штраф|неустойк|задолж|пошлин|ущерб|убытк|компенс',
          caseSensitive: false,
        ).hasMatch(low)) {
          continue;
        }
      }
      return (amount: amount, currency: currency ?? 'RUB');
    }
    for (final m in _amountWithSuffix.allMatches(text)) {
      if (_isVatAmountContext(text, m.start)) continue;
      if (_percentAfter(text, m.end)) continue;
      final amount = parseAmount(m.group(1));
      final currency = _currencyFromToken(m.group(2));
      if (amount == null || amount <= 0 || currency == null) continue;
      return (amount: amount, currency: currency);
    }
    for (final m in _amountWithPrefix.allMatches(text)) {
      if (_isVatAmountContext(text, m.start)) continue;
      final amount = parseAmount(m.group(2));
      final currency = _currencyFromPrefix(m.group(1));
      if (amount == null || amount <= 0 || currency == null) continue;
      return (amount: amount, currency: currency);
    }
    return null;
  }

  ({double? rate, double? amount}) _findVat(String text) {
    double? rate;
    final rm = _vatRatePattern.firstMatch(text);
    if (rm != null) {
      final r = double.tryParse(rm.group(1)!);
      if (r != null && r >= 0 && r <= 60) rate = r;
    }
    double? amount;
    for (final label in _vatLabel.allMatches(text)) {
      final tail = _tailUntilBoundary(text, label.end, 90);
      if (RegExp(
        r'не\s+облага|без\s+НДС|не\s+предусмотрен',
        caseSensitive: false,
      ).hasMatch(tail)) {
        continue;
      }
      for (final m in _vatAmountInTail.allMatches(tail)) {
        final amountText = m.group(1)!;
        // Reject percentages ("НДС 20%") accidentally treated as sums.
        if (_percentAfter(tail, m.start + amountText.length)) continue;
        final v = parseAmount(amountText);
        if (v != null && v > 0) {
          amount = v;
          break;
        }
      }
      if (amount != null) break;
    }
    return (rate: rate, amount: amount);
  }

  DateTime? _findIssueDate(String text, DateTime today) {
    for (final m in _issuePatterns.allMatches(text)) {
      final d = _dateFromJoin(m, 1, today);
      if (d != null) return d;
    }
    return null;
  }

  /// Finds a standalone date in the first few non-empty lines (e.g. the date
  /// printed on the contract header line when no "от ..." label was read).
  DateTime? _findHeaderDate(
    String text,
    DateTime today, {
    DateTime? birthDate,
  }) {
    final lines = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(5);
    for (final line in lines) {
      final low = line.toLowerCase();
      if (low.contains('рождения') ||
          low.contains('родил') ||
          low.contains('г.р') ||
          low.contains('г. р') ||
          low.contains('действ') ||
          low.contains('срок') ||
          low.contains('период')) {
        continue;
      }
      final m = _standaloneDate.firstMatch(line);
      if (m == null) continue;
      final d = _dateFromJoin(m, 1, today);
      if (d == null || d.year < 1990 || d.year > 2100) continue;
      if (birthDate != null &&
          d.year == birthDate.year &&
          d.month == birthDate.month &&
          d.day == birthDate.day) {
        continue;
      }
      return d;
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
    // `_date` contributes six capture groups (dayWord, monthWord, yearWord,
    // dayNum, monthNum, yearNum) and is repeated in every alternation branch,
    // so scan all six-group blocks for the one that actually matched.
    String? textDate;
    for (var base = start; base + 5 <= m.groupCount; base += 6) {
      final dWord = m.group(base);
      final mWord = m.group(base + 1);
      final yWord = m.group(base + 2);
      if (dWord != null && mWord != null && yWord != null) {
        textDate = '$dWord $mWord $yWord';
        break;
      }
      final day = m.group(base + 3);
      final month = m.group(base + 4);
      final year = m.group(base + 5);
      if (day != null && month != null && year != null) {
        textDate = '$day.$month.$year';
        break;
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
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[.,;:]+$'), '');
    if (cleaned.length < 2) return null;
    return cleaned;
  }

  static const _templates =
      <
        String,
        ({
          String id,
          String docType,
          String category,
          String title,
          String pattern,
        })
      >{
        'tpl_osago': (
          id: 'tpl_osago',
          docType: 'standard',
          category: 'Авто',
          title: 'Полис ОСАГО',
          pattern: r'ОСАГО|КАСКО|СТРАХОВОЙ\s+ПОЛИС',
        ),
        'tpl_intl_passport': (
          id: 'tpl_intl_passport',
          docType: 'standard',
          category: 'Личные документы',
          title: 'Заграничный паспорт',
          pattern: r'ЗАГРАНИЧН[А-Я]*\s+ПАСПОРТ|ПАСПОРТ\s+ГРАЖДАНИНА\s+РФ\s+ДЛЯ\s+ВЫЕЗДА',
        ),
        'tpl_driver': (
          id: 'tpl_driver',
          docType: 'standard',
          category: 'Авто',
          title: 'Водительское удостоверение',
          pattern: r'ВОДИТЕЛЬСК[А-Я]*\s+УДОСТОВЕРЕНИ|ВОДИТЕЛЬСК[А-Я]*\s+ПРАВ',
        ),
        'tpl_passport': (
          id: 'tpl_passport',
          docType: 'standard',
          category: 'Личные документы',
          title: 'Паспорт гражданина РФ',
          pattern: r'ПАСПОРТ\s+ГРАЖДАНИНА|ПАСПОРТ\s+РФ|ПАСПОРТ(?!\s+(?:ТРАНСПОРТН|ОТБ|САМОХОДН|ОБЪЕКТ|БЕЗОПАСН|МАРШРУТ))',
        ),
        'tpl_attestation': (
          id: 'tpl_attestation',
          docType: 'standard',
          category: 'Аттестации',
          title: 'Удостоверение / аттестация',
          pattern: r'ПРОТОКОЛ\s+ПРОВЕРКИ\s+ЗНАНИЙ|АТТЕСТАЦИ|УДОСТОВЕРЕНИЕ(?!\s+О\s+ПОВЕРКЕ)',
        ),
        'tpl_prescription': (
          id: 'tpl_prescription',
          docType: 'prescription',
          category: 'Предписания',
          title: 'Предписание',
          pattern: r'ПРЕДПИСАНИЕ',
        ),
        'tpl_contract': (
          id: 'tpl_contract',
          docType: 'standard',
          category: 'Договоры',
          title: 'Договор',
          pattern: r'ДОГОВОР|КОНТРАКТ',
        ),
        'tpl_poa': (
          id: 'tpl_poa',
          docType: 'standard',
          category: 'Личные документы',
          title: 'Доверенность',
          pattern: r'ДОВЕРЕННОСТЬ',
        ),
        'tpl_warranty': (
          id: 'tpl_warranty',
          docType: 'standard',
          category: 'Гарантии',
          title: 'Гарантийный талон',
          pattern: r'ГАРАНТИЙН[А-Я]*\s+ТАЛОН|ГАРАНТИЙН[А-Я]*\s+ЧЕК',
        ),
        'tpl_verification': (
          id: 'tpl_verification',
          docType: 'recurring',
          category: 'Поверки и ТО',
          title: 'Поверка / ТО',
          pattern: r'ПОВЕРК[А-Я]*|СВИДЕТЕЛЬСТВО\s+О\s+ПОВЕРКЕ|ТЕХНИЧЕСК[А-Я]*\s+ОСМОТР',
        ),
        'tpl_medical': (
          id: 'tpl_medical',
          docType: 'standard',
          category: 'Медицина',
          title: 'Медицинская справка / полис ДМС',
          pattern: r'МЕДИЦИНСК[А-Я]*\s+СПРАВК|МЕДСПРАВК|ПОЛИС\s+ДМС|ДОБРОВОЛЬН[А-Я]*\s+МЕДИЦИНСК',
        ),
        'tpl_upd': (
          id: 'tpl_upd',
          docType: 'standard',
          category: 'Бухгалтерия',
          title: 'УПД / Счёт-фактура',
          pattern: r'УНИВЕРСАЛЬН[А-Я]*\s+ПЕРЕДАТОЧН[А-Я]*\s+ДОКУМЕНТ|СЧ[ЕЁ]Т[\-\s]ФАКТУР|(?:^|[^А-ЯA-Z])УПД(?:[^А-ЯA-Z]|$)',
        ),
        'tpl_payment_order': (
          id: 'tpl_payment_order',
          docType: 'standard',
          category: 'Бухгалтерия',
          title: 'Платёжное поручение',
          pattern: r'ПЛАТ[ЕЁ]ЖН[А-Я]*\s+ПОРУЧЕНИ',
        ),
        'tpl_order': (
          id: 'tpl_order',
          docType: 'standard',
          category: 'Приказы и кадры',
          title: 'Приказ / Распоряжение',
          pattern: r'(?:^|[^А-ЯA-Z])ПРИКАЗ(?:[^А-ЯA-Z]|$)|РАСПОРЯЖЕНИ[ЕЯ]',
        ),
        'tpl_letter': (
          id: 'tpl_letter',
          docType: 'correspondence',
          category: 'Корреспонденция',
          title: 'Входящее письмо / запрос',
          pattern: r'ТРЕБОВАНИЕ|ЗАПРОС|ПРЕДСТАВЛЕНИЕ|ПРЕТЕНЗИ|ИСХОДЯЩЕЕ\s+ПИСЬМО|ВХОДЯЩЕЕ\s+ПИСЬМО',
        ),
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
    'tpl_medical': 'Медсправка / ДМС',
    'tpl_upd': 'УПД / Счёт-фактура',
    'tpl_payment_order': 'Платёжное поручение',
    'tpl_order': 'Приказ / Распоряжение',
  };

  static const _docTypeTitles = <String, String>{
    'standard': 'Документ со сроком',
    'correspondence': 'Входящее письмо',
    'prescription': 'Предписание',
    'contract': 'Договор / контракт',
    'recurring': 'Периодический регламент',
  };

  ({String id, String docType, String category, String title})? _detectTemplate(
    String text,
  ) {
    final upper = text.toUpperCase().replaceAll('Ё', 'Е');
    for (final entry in _templates.values) {
      if (RegExp(entry.pattern, caseSensitive: false).hasMatch(upper)) {
        return (
          id: entry.id,
          docType: entry.docType,
          category: entry.category,
          title: entry.title,
        );
      }
    }
    return null;
  }

  String? _detectTitle(
    String text,
    ({String id, String docType, String category, String title})? template,
  ) {
    if (template != null) {
      final lines = text
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.length >= 6)
          .toList();
      for (final line in lines) {
        final cleaned = line.replaceAll(RegExp(r'\s+'), ' ');
        if (RegExp(
          r'ПРЕДПИСАНИЕ|ОСАГО|СТРАХОВОЙ\s+ПОЛИС|УДОСТОВЕРЕНИЕ|ДОГОВОР|ЗАПРОС|ТРЕБОВАНИЕ|ПАСПОРТ|ДОВЕРЕННОСТЬ|ПОВЕРК',
          caseSensitive: false,
        ).hasMatch(cleaned)) {
          // Keep the heading but trim long tails after a number/date.
          final short = cleaned.length > 110
              ? '${cleaned.substring(0, 110).trim()}…'
              : cleaned;
          return short;
        }
      }
      return template.title;
    }
    // Unknown document type: derive a human heading from the first plausible
    // top line instead of leaving the card with the raw filename.
    final top = text
        .split('\n')
        .map((l) => l.trim().replaceAll(RegExp(r'\s+'), ' '))
        .where((l) => l.isNotEmpty)
        .take(10)
        .toList();
    final badLine = RegExp(
      r'ИНН|КПП|ОГРН|ОГРНИП|БИК|расч[её]тн|тел\.|телефон|адрес|e-?mail|@|https?://|г\.?\s*р\.?|родил|рождения|^[\d\s./-]+$|^(?:дата|срок|серия|выдан|выдач|госномер|снилс|вин|vin|полис|стоимость|сумма|цена|итого|всего|подписант|директор|начальник|руководитель|заказчик|поставщик|покупатель|контрагент)',
      caseSensitive: false,
    );
    final legalForm = RegExp(
      r'^(?:ООО|АО|ПАО|ЗАО|ОАО|ИП|ГБУ|ГКУ|МБУ|МКУ|ФГБУ|ФГКУ|ФГУП|ГУП|МУП|УФСБ|УМВД|ГУ\s|МЧС|РОСТРАНСНАДЗОР)\b',
      caseSensitive: false,
    );
    final boilerplate = RegExp(
      r'^(?:настоящ|в\s+соответствии|на\s+основании|просим|уведомляем|сообщаем|доводим|в\s+связи)',
      caseSensitive: false,
    );
    for (final line in top) {
      if (line.length < 4 || line.length > 90) continue;
      if (badLine.hasMatch(line) ||
          legalForm.hasMatch(line) ||
          boilerplate.hasMatch(line) ||
          _issuerHeader.hasMatch(line) ||
          _standaloneDate.hasMatch(line) ||
          _birthPatterns.hasMatch(line)) {
        continue;
      }
      final letters = RegExp(r'[А-Яа-яЁёA-Za-z]').allMatches(line).length;
      if (letters < 4) continue;
      return line.length > 70 ? '${line.substring(0, 70).trim()}…' : line;
    }
    return null;
  }
}
