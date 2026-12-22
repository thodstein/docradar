import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;

import '../../data/models.dart';

class DuplicateFileRef {
  const DuplicateFileRef({
    required this.attachmentId,
    required this.documentId,
    required this.title,
    required this.filename,
    required this.sizeBytes,
  });

  final String attachmentId;
  final String documentId;
  final String title;
  final String filename;
  final int sizeBytes;
}

class DuplicateShaGroup {
  const DuplicateShaGroup({required this.sha256, required this.files});
  final String sha256;
  final List<DuplicateFileRef> files;

  String get description {
    final titles = files.map((f) => '«${f.title}»').toSet().take(3).join(', ');
    return 'Файл уже существует в карточке $titles';
  }
}

class EmptyCardRef {
  const EmptyCardRef({
    required this.documentId,
    required this.title,
    required this.createdAt,
  });
  final String documentId;
  final String title;
  final int createdAt;
}

class DuplicateAudit {
  const DuplicateAudit({
    required this.groups,
    required this.emptyCards,
    required this.scannedAttachments,
    required this.scannedCards,
  });

  final List<DuplicateShaGroup> groups;
  final List<EmptyCardRef> emptyCards;
  final int scannedAttachments;
  final int scannedCards;

  int get duplicateFileCount =>
      groups.fold<int>(0, (s, g) => s + g.files.length - 1);
  bool get isClean => groups.isEmpty && emptyCards.isEmpty;
}

/// Offline SHA-256 deduplication pre-check and duplicate/empty-card audit.
class DeduplicationService {
  const DeduplicationService();

  Future<String> hashFile(File file) => Isolate.run(() => sha256FileSync(file));

  Future<String> hashBytes(Uint8List bytes) =>
      Isolate.run(() => sha256.convert(bytes).toString());

  static String sha256FileSync(File file) =>
      sha256.convert(file.readAsBytesSync()).toString();

  /// Groups active attachment rows by SHA-256 and finds completely empty
  /// cards (no attachments and no notes). Callers should pass visible
  /// (unlocked workspace) views so private data never leaks here.
  DuplicateAudit audit({
    required Iterable<DocumentView> views,
    bool includeEmptyCards = true,
  }) {
    final bySha = <String, List<DuplicateFileRef>>{};
    var attCount = 0;
    final cardList = views.where((v) => v.doc.isDeleted == 0).toList();
    for (final v in cardList) {
      for (final att in v.attachments) {
        if (att.isDeleted != 0) continue;
        attCount++;
        bySha
            .putIfAbsent(att.sha256Hash, () => [])
            .add(
              DuplicateFileRef(
                attachmentId: att.id,
                documentId: v.id,
                title: v.title,
                filename: att.originalFilename,
                sizeBytes: att.sizeBytes,
              ),
            );
      }
    }
    final groups =
        bySha.entries
            .where((e) => e.value.length > 1)
            .map((e) => DuplicateShaGroup(sha256: e.key, files: e.value))
            .toList()
          ..sort((a, b) => b.files.length.compareTo(a.files.length));
    final empty = <EmptyCardRef>[];
    if (includeEmptyCards) {
      for (final v in cardList) {
        final hasAtt = v.attachments.any((a) => a.isDeleted == 0);
        final hasNotes = (v.doc.notes ?? '').trim().isNotEmpty;
        final hasItems = v.actionItems.any((a) => a.isDeleted == 0);
        if (!hasAtt && !hasNotes && !hasItems) {
          empty.add(
            EmptyCardRef(
              documentId: v.id,
              title: v.title,
              createdAt: v.doc.createdAt,
            ),
          );
        }
      }
    }
    return DuplicateAudit(
      groups: groups,
      emptyCards: empty,
      scannedAttachments: attCount,
      scannedCards: cardList.length,
    );
  }
}
