/// Formats a one-line requisites string for the "Копировать реквизиты" action.
class RequisitesFormatter {
  RequisitesFormatter._();

  static const Map<String, String> _typeLabels = <String, String>{
    'prescription': 'Предписание',
    'contract': 'Договор',
    'correspondence': 'Письмо',
    'recurring': 'Регламент',
    'order': 'Приказ',
    'act': 'Акт',
    'invoice': 'Счёт',
  };

  static String format({
    required String docType,
    String? title,
    String? docNumber,
    DateTime? issueDate,
    String? issuer,
    DateTime? dueDate,
  }) {
    final rawType = docType.trim();
    final titleText = (title ?? '').trim();
    final mapped = _typeLabels[rawType.toLowerCase()];
    final String base;
    if (mapped != null) {
      base = mapped;
    } else if (titleText.isNotEmpty) {
      base = titleText;
    } else if (rawType.isNotEmpty && rawType.toLowerCase() != 'standard') {
      base = rawType;
    } else {
      base = 'Документ';
    }

    var number = (docNumber ?? '').trim();
    number = number.replaceFirst(RegExp(r'^№\s*'), '').trim();
    final issuerText = (issuer ?? '').trim();

    final buffer = StringBuffer(base);
    if (number.isNotEmpty) buffer.write(' № $number');
    if (issueDate != null) buffer.write(' от ${_formatDate(issueDate)}');
    if (issuerText.isNotEmpty) buffer.write(', выд. $issuerText');
    if (dueDate != null) buffer.write(', срок до ${_formatDate(dueDate)}');
    return buffer.toString().trim();
  }

  static String _formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.${date.year.toString().padLeft(4, '0')}';
  }
}
