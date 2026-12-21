/// Date helpers shared by the domain layer and the UI.
///
/// All persisted dates are Unix milliseconds at UTC midnight of the local
/// calendar date ("local midnight UTC normalized" from the specification).
library;

DateTime dateOnly(DateTime value) => DateTime(value.year, value.month, value.day);

/// Normalizes [value] to midnight and encodes it as a stable Unix-ms value.
int dateToMs(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day).millisecondsSinceEpoch;

DateTime? msToDate(int? ms) {
  if (ms == null) return null;
  final utc = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  return DateTime(utc.year, utc.month, utc.day);
}

String twoDigits(int n) => n.toString().padLeft(2, '0');

String formatDate(DateTime? date) {
  if (date == null) return '—';
  return '${twoDigits(date.day)}.${twoDigits(date.month)}.${date.year}';
}

String formatDateMs(int? ms) => formatDate(msToDate(ms));

String formatIsoDate(DateTime date) =>
    '${date.year}-${twoDigits(date.month)}-${twoDigits(date.day)}';

String formatDateTime(DateTime date) =>
    '${formatDate(date)} ${twoDigits(date.hour)}:${twoDigits(date.minute)}';

const _monthsGenitive = [
  'января',
  'февраля',
  'марта',
  'апреля',
  'мая',
  'июня',
  'июля',
  'августа',
  'сентября',
  'октября',
  'ноября',
  'декабря',
];

const _monthsNominative = [
  'Январь',
  'Февраль',
  'Март',
  'Апрель',
  'Май',
  'Июнь',
  'Июль',
  'Август',
  'Сентябрь',
  'Октябрь',
  'Ноябрь',
  'Декабрь',
];

const shortWeekdaysRu = ['ПН', 'ВТ', 'СР', 'ЧТ', 'ПТ', 'СБ', 'ВС'];

String monthNameRu(int month, {bool nominative = false}) =>
    (nominative ? _monthsNominative : _monthsGenitive)[month - 1];

String formatDateLongRu(DateTime date) =>
    '${date.day} ${monthNameRu(date.month)} ${date.year} г.';

/// Parses dd.MM.yyyy, dd.MM.yy, yyyy-MM-dd, dd/MM/yyyy and Russian textual
/// dates such as «12 февраля 2026».
DateTime? parseRuDate(String? raw, {DateTime? now}) {
  if (raw == null) return null;
  final text = raw.trim().toLowerCase().replaceAll('ё', 'е');
  if (text.isEmpty) return null;

  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(text);
  if (iso != null) {
    return _validDate(
      int.parse(iso.group(1)!),
      int.parse(iso.group(2)!),
      int.parse(iso.group(3)!),
    );
  }

  final numeric = RegExp(r'^(\d{1,2})[./\-](\d{1,2})[./\-](\d{4}|\d{2})').firstMatch(text);
  if (numeric != null) {
    final day = int.parse(numeric.group(1)!);
    final month = int.parse(numeric.group(2)!);
    var year = int.parse(numeric.group(3)!);
    if (year < 100) {
      final pivot = ((now ?? DateTime.now()).year % 100);
      year += year <= pivot + 20 ? 2000 : 1900;
    }
    return _validDate(year, month, day);
  }

  final textual = RegExp(r'(\d{1,2})\s*[»"”]?\s*([а-яa-z]+)\s+(\d{4})').firstMatch(text);
  if (textual != null) {
    final monthWord = textual.group(2)!;
    final idx = _monthsGenitive.indexWhere((m) => m.startsWith(monthWord.substring(0, monthWord.length.clamp(0, 3))));
    if (idx >= 0) {
      return _validDate(int.parse(textual.group(3)!), idx + 1, int.parse(textual.group(1)!));
    }
  }
  return null;
}

DateTime? _validDate(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final d = DateTime(year, month, day);
  if (d.year != year || d.month != month || d.day != day) return null;
  return d;
}

int calendarDaysBetween(DateTime from, DateTime to) =>
    dateOnly(to).difference(dateOnly(from)).inDays;

DateTime addCalendarDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

/// Declension for "день/дня/дней".
String pluralRu(int n, String one, String few, String many) {
  final abs = n.abs();
  final mod10 = abs % 10;
  final mod100 = abs % 100;
  if (mod10 == 1 && mod100 != 11) return one;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return few;
  return many;
}

String daysLeftRu(int n) {
  if (n < 0) {
    final a = -n;
    return 'Просрочено на $a ${pluralRu(a, 'день', 'дня', 'дней')}';
  }
  if (n == 0) return 'Срок сегодня';
  return 'Осталось $n ${pluralRu(n, 'день', 'дня', 'дней')}';
}
