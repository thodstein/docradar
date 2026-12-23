import '../utils/dr_date.dart';

/// Input document for the "upcoming expenses" financial calendar.
///
/// Kept independent from Drift so the calculation can be unit-tested without
/// a database.
class FinancialCalendarInput {
  const FinancialCalendarInput({
    required this.documentId,
    required this.dueDate,
    this.title = '',
    this.category = '',
    this.costAmount,
    this.costCurrency = 'RUB',
    this.isDeleted = false,
    this.isArchived = false,
    this.isDone = false,
  });

  final String documentId;
  final String title;
  final String category;
  final DateTime dueDate;
  final double? costAmount;
  final String? costCurrency;
  final bool isDeleted;
  final bool isArchived;
  final bool isDone;
}

class FinancialCalendarItem {
  const FinancialCalendarItem({
    required this.documentId,
    required this.title,
    required this.category,
    required this.dueDate,
    required this.amount,
    required this.currency,
    required this.daysLeft,
  });

  final String documentId;
  final String title;
  final String category;
  final DateTime dueDate;
  final double amount;
  final String currency;
  final int daysLeft;
}

class FinancialCurrencyTotal {
  const FinancialCurrencyTotal({
    required this.currency,
    required this.amount,
    required this.count,
  });

  final String currency;
  final double amount;
  final int count;
}

class FinancialCalendarWindow {
  const FinancialCalendarWindow({
    required this.days,
    required this.label,
    required this.items,
    required this.totals,
  });

  final int days;
  final String label;
  final List<FinancialCalendarItem> items;
  final List<FinancialCurrencyTotal> totals;
}

/// Upcoming expenses calculation for the dashboard widget
/// «Предстоящие расходы» (30 days / 90 days / 12 months).
class FinancialCalendar {
  const FinancialCalendar._();

  static const List<int> windows = [30, 90, 365];

  /// Computes the three expense windows for [docs] relative to [today].
  ///
  /// Only non-deleted, non-archived, not-done documents with a positive cost
  /// and a due date in `0..365` calendar days (inclusive) are included.
  /// Currencies are never mixed: totals are grouped per currency code.
  static List<FinancialCalendarWindow> compute(
    Iterable<FinancialCalendarInput> docs, {
    required DateTime today,
  }) {
    final todayDate = dateOnly(today);
    final maxDays = windows.last;
    final items = <FinancialCalendarItem>[];

    for (final doc in docs) {
      if (doc.isDeleted || doc.isArchived || doc.isDone) continue;
      final amount = doc.costAmount;
      if (amount == null || !amount.isFinite || amount <= 0) continue;

      final daysLeft = _calendarDaysBetween(todayDate, doc.dueDate);
      if (daysLeft < 0 || daysLeft > maxDays) continue;

      items.add(
        FinancialCalendarItem(
          documentId: doc.documentId,
          title: doc.title,
          category: doc.category,
          dueDate: doc.dueDate,
          amount: amount,
          currency: normalizeCurrency(doc.costCurrency),
          daysLeft: daysLeft,
        ),
      );
    }

    items.sort((a, b) {
      final byDate = a.dueDate.compareTo(b.dueDate);
      if (byDate != 0) return byDate;
      final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      if (byTitle != 0) return byTitle;
      final byRawTitle = a.title.compareTo(b.title);
      if (byRawTitle != 0) return byRawTitle;
      return a.documentId.compareTo(b.documentId);
    });

    return [for (final days in windows) _buildWindow(days, items)];
  }

  /// Convenience alias for the top-level [formatTotals] helper.
  static String formatTotals(List<FinancialCurrencyTotal> totals) =>
      _formatTotalsImpl(totals);

  /// Convenience alias for the top-level [currencySymbol] helper.
  static String currencySymbol(String? code) => _currencySymbolImpl(code);
}

/// Normalises a currency code: trims, uppercases and falls back to `RUB`
/// when the value is empty or not a three-letter code.
String normalizeCurrency(String? code) {
  final normalized = (code ?? '').trim().toUpperCase();
  if (normalized.isEmpty) return 'RUB';
  return _currencyCodePattern.hasMatch(normalized) ? normalized : 'RUB';
}

final RegExp _currencyCodePattern = RegExp(r'^[A-Z]{3}$');

/// Human-readable currency symbol (falls back to the code itself).
String currencySymbol(String? code) => _currencySymbolImpl(code);

String _currencySymbolImpl(String? code) {
  final currency = normalizeCurrency(code);
  return switch (currency) {
    'RUB' => '₽',
    'USD' => r'$',
    'EUR' => '€',
    'KZT' => '₸',
    'CNY' => '¥',
    'BYN' => 'Br',
    'GBP' => '£',
    'UAH' => '₴',
    'TRY' => '₺',
    _ => currency,
  };
}

/// Formats grouped totals for the UI, e.g. `1 234 ₽` or
/// `1 234 ₽ · 200 $`.
String formatTotals(List<FinancialCurrencyTotal> totals) =>
    _formatTotalsImpl(totals);

String _formatTotalsImpl(List<FinancialCurrencyTotal> totals) {
  if (totals.isEmpty) return '';
  return totals
      .map(
        (total) =>
            '${_formatAmount(total.amount)} ${_currencySymbolImpl(total.currency)}',
      )
      .join(' · ');
}

String _formatAmount(double amount) {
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
  return '$sign$buf';
}

int _calendarDaysBetween(DateTime today, DateTime dueDate) {
  final from = DateTime.utc(today.year, today.month, today.day);
  final to = DateTime.utc(dueDate.year, dueDate.month, dueDate.day);
  return to.difference(from).inDays;
}

String _windowLabel(int days) => switch (days) {
  365 => '12 мес.',
  _ => '$days дн.',
};

FinancialCalendarWindow _buildWindow(
  int days,
  List<FinancialCalendarItem> items,
) {
  final windowItems = items.where((item) => item.daysLeft <= days).toList();
  final sums = <String, double>{};
  final counts = <String, int>{};
  for (final item in windowItems) {
    sums[item.currency] = (sums[item.currency] ?? 0) + item.amount;
    counts[item.currency] = (counts[item.currency] ?? 0) + 1;
  }

  final totals = [
    for (final entry in sums.entries)
      FinancialCurrencyTotal(
        currency: entry.key,
        amount: entry.value,
        count: counts[entry.key]!,
      ),
  ];
  totals.sort((a, b) {
    if (a.currency == b.currency) return 0;
    if (a.currency == 'RUB') return -1;
    if (b.currency == 'RUB') return 1;
    return a.currency.compareTo(b.currency);
  });

  return FinancialCalendarWindow(
    days: days,
    label: _windowLabel(days),
    items: windowItems,
    totals: totals,
  );
}
