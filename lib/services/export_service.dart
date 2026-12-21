import 'dart:io';
import 'dart:typed_data';

import '../core/database/app_database.dart' show Attachment;
import '../core/pdf/bundle_models.dart';
import '../core/pdf/pdf_bundle_builder.dart';
import '../core/pdf/pdf_page_editor.dart';
import '../core/pdf/qr_label_builder.dart';
import '../core/pdf/redaction_renderer.dart';
import '../core/utils/dr_date.dart';
import '../data/document_repository.dart';
import '../data/models.dart';
import 'font_service.dart';
import 'pdf_render_service.dart';

class BundleBuildProgress {
  const BundleBuildProgress(this.fraction, this.stage);
  final double fraction;
  final String stage;
}

class BuiltBundle {
  const BuiltBundle({required this.result, required this.estimatedSourceBytes, required this.pagesRendered});
  final BundlePdfResult result;
  final int estimatedSourceBytes;
  final int pagesRendered;
}

/// Turns stored encrypted attachments into raster pages, applies Safe
/// Redaction (burned into pixels) and delegates PDF assembly to
/// [PdfBundleBuilder]. All decrypted temp files live in the vault's isolated
/// `tmp` folder and are removed in `finally`.
class ExportService {
  ExportService({required this.repo});

  final VaultRepository repo;

  static const attachmentRoleLabels = <String, String>{
    'primary': 'Основной документ',
    'response': 'Ответ / сопроводительное',
    'proof': 'Подтверждение (квитанция, опись)',
    'receipt': 'Квитанция / чек',
    'other': 'Прочее',
  };

  static String roleLabel(String role) => attachmentRoleLabels[role] ?? role;

  /// Rasterizes one attachment (decrypting it into an isolated temp file).
  Future<List<RasterPage>> rasterizeAttachment(
    Attachment att, {
    CompressionPreset preset = CompressionPreset.balanced,
    int? dpiOverride,
  }) async {
    final tempDir = repo.blobs.tempDir;
    if (!tempDir.existsSync()) tempDir.createSync(recursive: true);
    final safeName = att.originalFilename.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final tmp = File('${tempDir.path}${Platform.pathSeparator}exp_${att.id}_$safeName');
    try {
      final bytes = await repo.blobs.decryptBytes(att.blobUuid, repo.dek, expectedSha256: att.sha256Hash);
      await tmp.writeAsBytes(bytes, flush: true);
      final dpi = dpiOverride != null ? dpiOverride.toDouble() : (preset.targetDpi == 0 ? 150.0 : preset.targetDpi.toDouble());
      return await PdfRenderService.rasterizeFile(
        tmp,
        mimeType: att.mimeType,
        filename: att.originalFilename,
        dpi: dpi,
        jpegQuality: preset.jpegQuality,
        maxBytes: preset.maxBytes,
      );
    } finally {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
    }
  }

  /// Renders one attachment page for the Safe Redaction editor / page editor.
  Future<List<RasterPage>> pagesForEditing(Attachment att, {int dpi = 140}) =>
      rasterizeAttachment(att, dpiOverride: dpi);

  Future<BuiltBundle> buildBundle(
    List<DocumentView> docs, {
    required BundlePdfOptions options,
    void Function(BundleBuildProgress progress)? onProgress,
    int? overrideDpi,
  }) async {
    if (docs.isEmpty) {
      throw const BundleExportException('Выберите хотя бы один документ для выгрузки.');
    }
    final fonts = await FontService.load();
    final presets = options.preset;
    final dpi = overrideDpi ?? (presets.targetDpi == 0 ? 144 : presets.targetDpi);
    final bundleDocs = <BundleDocument>[];
    var sourceBytes = 0;
    var renderedPages = 0;
    final totalSteps = docs.fold<int>(1, (s, d) => s + d.attachments.length);
    var step = 0;

    for (final view in docs) {
      final attPages = <BundleAttachmentPages>[];
      for (final att in view.attachments) {
        onProgress?.call(BundleBuildProgress(step / totalSteps * 0.75, 'Рендер: ${view.title} · ${att.originalFilename}'));
        sourceBytes += att.sizeBytes;
        List<RasterPage> pages;
        try {
          pages = await rasterizeAttachment(att, preset: presets, dpiOverride: dpi);
        } catch (e) {
          pages = const [];
        }
        // Apply Safe Redaction zones: burned into the raster pixels.
        final zonesByPage = options.redactions[att.id];
        if (zonesByPage != null && zonesByPage.isNotEmpty) {
          final next = <RasterPage>[];
          for (var i = 0; i < pages.length; i++) {
            final zones = zonesByPage[i];
            final page = pages[i];
            if (zones == null || zones.isEmpty) {
              next.add(page);
              continue;
            }
            final burned = RedactionRenderer.burn(page.imageBytes, zones, quality: presets.jpegQuality);
            next.add(RasterPage(
              imageBytes: burned,
              width: page.width,
              height: page.height,
              mimeType: 'image/jpeg',
              sourceLabel: page.sourceLabel,
            ));
          }
          pages = next;
        }
        renderedPages += pages.length;
        attPages.add(BundleAttachmentPages(
          attachmentId: att.id,
          filename: att.originalFilename,
          role: att.role,
          pages: pages,
          actionItemId: att.actionItemId,
        ));
        step++;
      }
      bundleDocs.add(BundleDocument(
        id: view.id,
        title: view.title,
        docType: view.doc.docType,
        docNumber: view.doc.docNumber,
        issueDate: view.issueDate,
        dueDate: view.effectiveDueDate,
        category: view.doc.category,
        ownerName: view.doc.ownerName,
        issuer: view.doc.issuer,
        actionItems: [
          for (final a in view.actionItems.where((a) => a.isDeleted == 0))
            BundleActionItem(
              id: a.id,
              number: a.itemNumber ?? '',
              description: a.description,
              status: a.status,
              assignee: a.assignee,
              dueDate: msToDate(a.dueDate),
            ),
        ],
        attachments: attPages,
      ));
    }

    onProgress?.call(const BundleBuildProgress(0.8, 'Сборка PDF, оглавление и закладки'));
    final built = await PdfBundleBuilder.build(bundleDocs, options, fonts);
    onProgress?.call(const BundleBuildProgress(1.0, 'Готово'));
    return BuiltBundle(result: built, estimatedSourceBytes: sourceBytes, pagesRendered: renderedPages);
  }

  Future<Uint8List> buildQrLabel({
    required String uri,
    required String title,
    String subtitle = '',
    DateTime? deadline,
    String storageLocation = '',
    int copies = 4,
  }) async {
    final fonts = await FontService.load();
    return QrLabelBuilder.buildSheet(
      QrLabelData(uri: uri, title: title, subtitle: subtitle, deadline: deadline, storageLocation: storageLocation),
      fonts,
      copies: copies,
    );
  }

  /// Builds a PDF from edited raster pages (rotate/reorder/delete in the page
  /// editor) and returns its bytes.
  Future<Uint8List> buildEditedPdf(List<EditablePage> pages) async {
    final fonts = await FontService.load();
    return PdfPageEditor.buildPdf(pages, fonts);
  }
}

/// Convenience helpers for exporting bytes to a file chosen by the user.
Future<File> writeExportFile(String path, Uint8List bytes) async {
  final file = File(path);
  if (!file.parent.existsSync()) file.parent.createSync(recursive: true);
  await file.writeAsBytes(bytes, flush: true);
  return file;
}
