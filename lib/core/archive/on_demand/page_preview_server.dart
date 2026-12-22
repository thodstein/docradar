import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;

import '../../../data/document_repository.dart';
import 'page_preview_service.dart';

class PagePreviewResult {
  const PagePreviewResult({
    required this.bytes,
    required this.mimeType,
    required this.pageIndex,
  });
  final Uint8List bytes;
  final String mimeType;
  final int pageIndex;
}

/// Server-side handler for `GET /api/v1/blobs/{uuid}/page/{n}`.
/// Renders a single PDF/image page offline from the encrypted blob without
/// writing decrypted temporary files and returns compact WebP/JPEG bytes
/// (default budget 250 KB). Authentication is enforced by [SyncServer] before
/// this handler runs.
class PagePreviewServer {
  const PagePreviewServer._();

  static final RegExp _routePattern = RegExp(
    r'^/api/v1/blobs/([0-9a-fA-F-]{36})/page/(\d+)$',
  );

  static ({String blobUuid, int pageIndex})? parsePath(String path) {
    final m = _routePattern.firstMatch(path);
    if (m == null) return null;
    final page = int.tryParse(m.group(2)!) ?? -1;
    if (page < 0) return null;
    return (blobUuid: m.group(1)!, pageIndex: page);
  }

  /// Loads attachment metadata for [blobUuid] (visible non-deleted row is
  /// preferred) and renders the requested page in an isolate.
  static Future<PagePreviewResult?> render({
    required VaultRepository repo,
    required String blobUuid,
    required int pageIndex,
    int dpi = 120,
    String format = 'webp',
  }) async {
    final safeDpi = dpi.clamp(36, 300);
    final safeFormat =
        format.toLowerCase() == 'jpeg' || format.toLowerCase() == 'jpg'
        ? 'jpeg'
        : 'webp';
    final rows = await repo.db
        .customSelect(
          'SELECT original_filename, mime_type FROM attachments '
          'WHERE blob_uuid = ? AND is_deleted = 0 LIMIT 1',
          variables: [Variable.withString(blobUuid)],
        )
        .get();
    var filename = 'document.pdf';
    var mimeType = 'application/pdf';
    if (rows.isNotEmpty) {
      filename = (rows.first.data['original_filename'] ?? 'document.pdf')
          .toString();
      mimeType = (rows.first.data['mime_type'] ?? '').toString().trim();
      if (mimeType.isEmpty) {
        mimeType = VaultRepository.guessMimeType(filename);
      }
    }
    if (!repo.blobs.exists(blobUuid)) return null;
    final bytes = await PagePreviewService.renderBlobPage(
      blobs: repo.blobs,
      dek: repo.dek,
      blobUuid: blobUuid,
      filename: filename,
      mimeType: mimeType,
      pageIndex: pageIndex,
      dpi: safeDpi,
      format: safeFormat,
      maxBytes: PagePreviewService.maxBytesDefault,
    );
    if (bytes == null || bytes.isEmpty) return null;
    return PagePreviewResult(
      bytes: bytes,
      mimeType: safeFormat == 'jpeg' ? 'image/jpeg' : 'image/webp',
      pageIndex: pageIndex,
    );
  }
}
