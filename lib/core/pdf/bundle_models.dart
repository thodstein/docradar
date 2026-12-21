import 'dart:typed_data';

/// A normalized rectangle (0..1 of page width/height) selected by the operator
/// for irreversible Safe Redaction.
class NormalizedRect {
  const NormalizedRect({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;

  NormalizedRect clamp() {
    final l = left.clamp(0.0, 1.0);
    final t = top.clamp(0.0, 1.0);
    final w = width.clamp(0.0, 1.0 - l);
    final h = height.clamp(0.0, 1.0 - t);
    return NormalizedRect(left: l, top: t, width: w, height: h);
  }

  Map<String, dynamic> toJson() => {'left': left, 'top': top, 'width': width, 'height': height};

  factory NormalizedRect.fromJson(Map<String, dynamic> json) => NormalizedRect(
        left: (json['left'] as num).toDouble(),
        top: (json['top'] as num).toDouble(),
        width: (json['width'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
      );

  @override
  bool operator ==(Object other) =>
      other is NormalizedRect && other.left == left && other.top == top && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(left, top, width, height);

  @override
  String toString() => 'NormalizedRect($left,$top,$width,$height)';
}

/// One rasterized page ready to be embedded into a generated PDF.
class RasterPage {
  const RasterPage({
    required this.imageBytes,
    required this.width,
    required this.height,
    this.mimeType = 'image/jpeg',
    this.sourceLabel = '',
  });

  /// JPEG or PNG bytes. Rasterization at this point is what makes Safe
  /// Redaction irreversible — no hidden text layer survives.
  final Uint8List imageBytes;
  final int width;
  final int height;
  final String mimeType;
  final String sourceLabel;

  RasterPage copyWith({Uint8List? imageBytes, int? width, int? height, String? mimeType, String? sourceLabel}) =>
      RasterPage(
        imageBytes: imageBytes ?? this.imageBytes,
        width: width ?? this.width,
        height: height ?? this.height,
        mimeType: mimeType ?? this.mimeType,
        sourceLabel: sourceLabel ?? this.sourceLabel,
      );
}

class BundleAttachmentPages {
  const BundleAttachmentPages({
    required this.attachmentId,
    required this.filename,
    required this.role,
    required this.pages,
    this.actionItemId,
  });

  final String attachmentId;
  final String filename;
  final String role; // primary | response | proof | receipt | other
  final List<RasterPage> pages;
  final String? actionItemId;
}

class BundleActionItem {
  const BundleActionItem({
    required this.id,
    required this.number,
    required this.description,
    required this.status,
    this.assignee,
    this.dueDate,
  });

  final String id;
  final String number;
  final String description;
  final String status;
  final String? assignee;
  final DateTime? dueDate;
}

class BundleDocument {
  const BundleDocument({
    required this.id,
    required this.title,
    required this.docType,
    required this.attachments,
    this.docNumber,
    this.issueDate,
    this.dueDate,
    this.category,
    this.ownerName,
    this.issuer,
    this.actionItems = const [],
  });

  final String id;
  final String title;
  final String docType;
  final String? docNumber;
  final DateTime? issueDate;
  final DateTime? dueDate;
  final String? category;
  final String? ownerName;
  final String? issuer;
  final List<BundleActionItem> actionItems;
  final List<BundleAttachmentPages> attachments;

  int get pageCount => attachments.fold(0, (sum, a) => sum + a.pages.length);
  bool get isPrescription => docType == 'prescription';
}

enum CompressionPreset {
  original('Оригинал', 0, 94, null),
  balanced('Сбалансированный (150 DPI)', 150, 82, null),
  mail10('Для почты ≤ 10 МБ', 120, 72, 10 * 1024 * 1024),
  mail20('Для почты ≤ 20 МБ', 150, 78, 20 * 1024 * 1024);

  const CompressionPreset(this.label, this.targetDpi, this.jpegQuality, this.maxBytes);
  final String label;
  final int targetDpi;
  final int jpegQuality;
  final int? maxBytes;
}

class BundlePdfOptions {
  const BundlePdfOptions({
    this.title = 'Пакет документов',
    this.includeTitlePage = true,
    this.includeToc = true,
    this.watermarkText = '',
    this.prescriptionMode = false,
    this.preset = CompressionPreset.balanced,
    this.redactions = const {},
    this.builtAt,
    this.vaultLabel = '',
  });

  final String title;
  final bool includeTitlePage;
  final bool includeToc;
  final String watermarkText;
  final bool prescriptionMode;
  final CompressionPreset preset;

  /// attachmentId -> page index -> redaction rectangles.
  final Map<String, Map<int, List<NormalizedRect>>> redactions;
  final DateTime? builtAt;
  final String vaultLabel;
}

class BundlePdfResult {
  const BundlePdfResult({
    required this.bytes,
    required this.pageCount,
    required this.outlineTitles,
    required this.builtWithQuality,
  });

  final Uint8List bytes;
  final int pageCount;
  final List<String> outlineTitles;
  final int builtWithQuality;
}

class BundleExportException implements Exception {
  const BundleExportException(this.message);
  final String message;
  @override
  String toString() => message;
}
