import '../database/app_database.dart';

/// Exact duplicate file match found by SHA-256.
class ExactDuplicate {
  const ExactDuplicate({required this.existingSha, required this.existingAttachmentId, required this.documentId, required this.documentTitle});
  final String existingSha;
  final String existingAttachmentId;
  final String documentId;
  final String documentTitle;
}

/// Logical card duplicate candidate found by `doc_number + issue_date`.
class LogicalDuplicate {
  const LogicalDuplicate({required this.document, required this.reason});
  final Document document;
  final String reason;
}

/// Deduplication helpers:
/// * exact files are matched by SHA-256 against `attachments`;
/// * logical cards are matched by normalized `doc_number + issue_date`
///   (only when the number is non-empty).
class Deduplicator {
  const Deduplicator();

  static String normalizeDocNumber(String? number) =>
      (number ?? '').toLowerCase().replaceAll(RegExp(r'[\s№#\-–—_/\\.,]'), '').trim();

  static String? logicalKey(String? docNumber, DateTime? issueDate) {
    final n = normalizeDocNumber(docNumber);
    if (n.isEmpty) return null;
    final d = issueDate == null ? '' : '${issueDate.year}-${issueDate.month.toString().padLeft(2, '0')}-${issueDate.day.toString().padLeft(2, '0')}';
    return '$n|$d';
  }

  ExactDuplicate? findExactBySha(Iterable<Attachment> attachments, String sha256) {
    for (final att in attachments) {
      if (att.isDeleted == 0 && att.sha256Hash == sha256) {
        return ExactDuplicate(
          existingSha: sha256,
          existingAttachmentId: att.id,
          documentId: att.documentId,
          documentTitle: '',
        );
      }
    }
    return null;
  }

  /// Finds cards with the same number and issue date. Returns an empty list
  /// when [docNumber] is empty (numbers alone are not enough).
  List<LogicalDuplicate> findLogicalDuplicates({
    required Iterable<Document> documents,
    required String? docNumber,
    required DateTime? issueDate,
    String? excludeId,
  }) {
    if (normalizeDocNumber(docNumber).isEmpty) return const [];
    final candidateKey = logicalKey(docNumber, issueDate);
    return documents
        .where((d) =>
            d.isDeleted == 0 &&
            d.id != excludeId &&
            logicalKey(d.docNumber, d.issueDate == null ? null : DateTime.fromMillisecondsSinceEpoch(d.issueDate!, isUtc: true)) == candidateKey)
        .map((d) => LogicalDuplicate(
              document: d,
              reason: 'Совпадает № документа и дата: ${d.title}',
            ))
        .toList();
  }

  static String exactDuplicateMessage(String title) =>
      'Этот файл уже есть в карточке «${title.isEmpty ? 'Без названия' : title}»';
}
