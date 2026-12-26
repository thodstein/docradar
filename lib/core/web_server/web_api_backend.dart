import 'dart:typed_data';

/// Page preview rendered locally and encrypted with the web API key before it
/// leaves the home PC.
class WebPagePreview {
  const WebPagePreview({required this.bytes, required this.mimeType});
  final Uint8List bytes;
  final String mimeType;
}

class WebExportFile {
  const WebExportFile({
    required this.bytes,
    required this.filename,
    required this.mimeType,
  });
  final Uint8List bytes;
  final String filename;
  final String mimeType;
}

class WebUploadRequest {
  const WebUploadRequest({
    required this.blobUuid,
    required this.filename,
    required this.mimeType,
    required this.encryptedBlob,
    required this.nonceB64,
    required this.sha256,
    required this.sizeBytes,
    required this.plainBytes,
    this.folderId,
  });

  final String blobUuid;
  final String filename;
  final String mimeType;
  final Uint8List encryptedBlob;
  final String nonceB64;
  final String sha256;
  final int sizeBytes;
  final int plainBytes;
  final String? folderId;
}

/// Bridge between the embedded shelf server and the unlocked vault. The
/// implementation lives in the app layer; routes/tests use this narrow
/// contract (or a fake in tests).
abstract interface class WebApiBackend {
  bool get isReady;

  /// Raw 256-bit vault DEK (only while the vault is unlocked in this process).
  Uint8List get dek;

  /// Public-for-an-authenticated-PIN vault metadata: salt, KDF params,
  /// wrapped DEK and `vault_kcv`. Never contains the master password or DEK.
  Map<String, dynamic> vaultMeta();

  Future<Map<String, dynamic>> bootstrap();

  Future<List<Map<String, dynamic>>> search(String query);

  Future<Map<String, dynamic>?> documentDetail(String id);

  /// Original DRB1-encrypted blob bytes (browser decrypts them in RAM).
  Future<Uint8List?> encryptedBlob(String blobUuid);

  Future<WebPagePreview?> pagePreview(
    String blobUuid,
    int pageIndex, {
    int dpi = 120,
    String format = 'webp',
  });

  Future<Map<String, dynamic>> importEncrypted(WebUploadRequest upload);

  Future<WebExportFile?> exportBundle({
    required List<String> documentIds,
    required String format,
    String? password,
  });

  /// Public GitHub Releases metadata (and update manifest summary) for the
  /// «Релизы GitHub» view. [refresh] asks the PC to re-fetch online sources;
  /// otherwise cached data is returned. Never contains document data or keys.
  Future<Map<String, dynamic>> releases({bool refresh = false});

  /// Creates an archive folder from the authenticated Web client.
  Future<Map<String, dynamic>> createFolder({
    required String name,
    String? parentId,
  });

  /// Moves a document into [folderId] (or root when `null`) and optionally
  /// updates its archive state.
  Future<Map<String, dynamic>> moveDocument({
    required String documentId,
    String? folderId,
    bool? isArchived,
  });

  /// Creates or updates a document card from the authenticated Web client.
  Future<Map<String, dynamic>> upsertDocument({
    String? id,
    required String title,
    String? docType,
    String? docNumber,
    String? issuer,
    String? notes,
    String? folderId,
    int? dueDateMs,
  });
}
