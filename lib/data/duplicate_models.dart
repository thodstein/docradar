import '../core/database/app_database.dart';
import 'models.dart';

/// Active attachments sharing the same SHA-256 (exact file duplicates).
class DuplicateFileGroup {
  const DuplicateFileGroup({
    required this.sha256,
    required this.attachments,
    required this.views,
  });

  final String sha256;
  final List<Attachment> attachments;

  /// Document views keyed by document id for the documents referenced above.
  final Map<String, DocumentView> views;

  String get title => attachments.isEmpty ? '' : (views[attachments.first.documentId]?.title ?? attachments.first.originalFilename);
}

/// Cards sharing the same non-empty document number and issue date
/// (logical duplicates, section 5.3 of the spec).
class DuplicateCardGroup {
  const DuplicateCardGroup({required this.key, required this.views});
  final String key;
  final List<DocumentView> views;
}
