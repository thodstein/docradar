/// Progress and outcome of a bulk folder import (BulkImportService).
enum BulkImportStatus { idle, scanning, importing, paused, cancelled, done }

class BulkImportState {
  const BulkImportState({
    this.status = BulkImportStatus.idle,
    this.totalFiles = 0,
    this.processedFiles = 0,
    this.importedFiles = 0,
    this.duplicateFiles = 0,
    this.failedFiles = 0,
    this.createdFolders = 0,
    this.totalBytes = 0,
    this.currentRelativePath = '',
    this.createdDocumentIds = const [],
    this.message = '',
  });

  final BulkImportStatus status;
  final int totalFiles;
  final int processedFiles;
  final int importedFiles;
  final int duplicateFiles;
  final int failedFiles;
  final int createdFolders;
  final int totalBytes;
  final String currentRelativePath;
  final List<String> createdDocumentIds;
  final String message;

  bool get isRunning =>
      status == BulkImportStatus.scanning ||
      status == BulkImportStatus.importing ||
      status == BulkImportStatus.paused;
  bool get isTerminal =>
      status == BulkImportStatus.done || status == BulkImportStatus.cancelled;

  double get fraction =>
      totalFiles <= 0 ? 0 : (processedFiles / totalFiles).clamp(0.0, 1.0);

  BulkImportState copyWith({
    BulkImportStatus? status,
    int? totalFiles,
    int? processedFiles,
    int? importedFiles,
    int? duplicateFiles,
    int? failedFiles,
    int? createdFolders,
    int? totalBytes,
    String? currentRelativePath,
    List<String>? createdDocumentIds,
    String? message,
  }) => BulkImportState(
    status: status ?? this.status,
    totalFiles: totalFiles ?? this.totalFiles,
    processedFiles: processedFiles ?? this.processedFiles,
    importedFiles: importedFiles ?? this.importedFiles,
    duplicateFiles: duplicateFiles ?? this.duplicateFiles,
    failedFiles: failedFiles ?? this.failedFiles,
    createdFolders: createdFolders ?? this.createdFolders,
    totalBytes: totalBytes ?? this.totalBytes,
    currentRelativePath: currentRelativePath ?? this.currentRelativePath,
    createdDocumentIds: createdDocumentIds ?? this.createdDocumentIds,
    message: message ?? this.message,
  );
}

/// Cooperative pause/cancel token checked between files (never mid-SQL).
class BulkImportControl {
  bool _paused = false;
  bool _cancelled = false;

  bool get isPaused => _paused;
  bool get isCancelled => _cancelled;

  void pause() => _paused = true;
  void resume() => _paused = false;
  void cancel() {
    _cancelled = true;
    _paused = false;
  }
}
