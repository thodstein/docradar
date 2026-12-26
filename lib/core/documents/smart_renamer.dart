import '../../data/models.dart';
import '../utils/dr_date.dart';

/// Deterministic template-based document renamer for bulk registry actions.
///
/// Supported placeholders: `{year}`, `{month}`, `{doc_type}`, `{issuer}`,
/// `{doc_number}`, `{category}`, `{owner}`, `{title}`.
class SmartRenamer {
  const SmartRenamer._();

  static const Map<String, String> _docTypeLabels = {
    'standard': 'Документ',
    'prescription': 'Предписание',
    'correspondence': 'Письмо',
    'contract': 'Договор',
    'recurring': 'Регламент',
  };

  static const List<({String template, String label})> presets = [
    (
      template: '{year}-{month} · {doc_type} · {issuer} №{doc_number}',
      label: 'Год-Месяц · Тип · Орган №Номер',
    ),
    (
      template: '{doc_type} №{doc_number} ({issuer})',
      label: 'Тип №Номер (Орган)',
    ),
    (
      template: '{category} — {title} ({year})',
      label: 'Категория — Название (Год)',
    ),
    (
      template: '{year} · {owner} · {title}',
      label: 'Год · Ответственный · Название',
    ),
  ];

  static String format(DocumentView view, String template) {
    final dt = msToDate(view.doc.issueDate) ??
        msToDate(view.doc.dueDate) ??
        DateTime.now();
    final year = dt.year.toString();
    final month = dt.month.toString().padLeft(2, '0');
    final typeLabel = _docTypeLabels[view.doc.docType] ?? view.doc.docType;
    final issuer = (view.doc.issuer ?? '').trim();
    final number = (view.doc.docNumber ?? '').trim();
    final category = (view.doc.category ?? '').trim();
    final owner = (view.doc.ownerName ?? '').trim();
    final title = view.doc.title.trim();

    var out = template
        .replaceAll('{year}', year)
        .replaceAll('{month}', month)
        .replaceAll('{doc_type}', typeLabel)
        .replaceAll('{issuer}', issuer)
        .replaceAll('{doc_number}', number)
        .replaceAll('{category}', category)
        .replaceAll('{owner}', owner)
        .replaceAll('{title}', title);

    // Clean up orphaned separators/empty brackets when optional fields are blank.
    out = out
        .replaceAll('№ ', ' ')
        .replaceAll(RegExp(r'№(?=\s|$|[·—\-\)])'), '')
        .replaceAll(RegExp(r'\(\s*\)'), '')
        .replaceAll(RegExp(r'\s*[·—]\s*(?=[·—]|$)'), '')
        .replaceAll(RegExp(r'^[·—\-\s]+'), '')
        .replaceAll(RegExp(r'[·—\-\s]+$'), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();

    return out.isEmpty ? title : (out.length > 140 ? out.substring(0, 140).trim() : out);
  }
}
