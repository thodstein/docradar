import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../utils/dr_date.dart';
import 'bundle_models.dart';
import 'redaction_renderer.dart';
import 'watermark_painter.dart';

class BundleFonts {
  const BundleFonts({required this.regular, required this.bold});
  final Uint8List regular;
  final Uint8List bold;
}

class BundlePdfRequest {
  const BundlePdfRequest({
    required this.documents,
    required this.options,
    required this.fonts,
  });
  final List<BundleDocument> documents;
  final BundlePdfOptions options;
  final BundleFonts fonts;
}

/// Entry point suitable for `Isolate.run`.
Future<BundlePdfResult> buildBundlePdfIsolate(BundlePdfRequest request) =>
    PdfBundleBuilder.build(request.documents, request.options, request.fonts);

class _PlannedPart {
  _PlannedPart({
    required this.doc,
    required this.attachment,
    required this.item,
  });
  final BundleDocument doc;
  final BundleAttachmentPages attachment;
  final BundleActionItem? item;
}

class _DocPlan {
  _DocPlan(this.doc, this.parts, this.summaryPages);
  final BundleDocument doc;
  final List<_PlannedPart> parts;
  final int summaryPages;
  int get contentPages =>
      parts.fold(0, (s, p) => s + p.attachment.pages.length) + summaryPages;
}

class PdfBundleBuilder {
  const PdfBundleBuilder._();

  static const int _summaryRowsPerPage = 20;
  static const int _tocRowsPerPage = 12;

  static int _roleOrder(String role) => switch (role) {
    'primary' => 0,
    'response' => 1,
    'proof' => 2,
    'receipt' => 3,
    _ => 4,
  };

  static int _compareItemNumber(String? a, String? b) {
    final pa = RegExp(r'\d+')
        .allMatches(a ?? '')
        .map((m) => int.tryParse(m.group(0)!) ?? 0)
        .toList();
    final pb = RegExp(r'\d+')
        .allMatches(b ?? '')
        .map((m) => int.tryParse(m.group(0)!) ?? 0)
        .toList();
    for (var i = 0; i < pa.length && i < pb.length; i++) {
      final c = pa[i].compareTo(pb[i]);
      if (c != 0) return c;
    }
    return (a ?? '').compareTo(b ?? '');
  }

  static List<_DocPlan> _plan(
    List<BundleDocument> docs,
    BundlePdfOptions options,
  ) {
    final plans = <_DocPlan>[];
    for (final doc in docs) {
      final parts = <_PlannedPart>[];
      var summaryPages = 0;
      final usePrescription = options.prescriptionMode && doc.isPrescription;
      if (usePrescription) {
        final items = [...doc.actionItems]
          ..sort((a, b) => _compareItemNumber(a.number, b.number));
        summaryPages = (items.isEmpty
            ? 1
            : (items.length / _summaryRowsPerPage).ceil());
        final byItem = <String, List<BundleAttachmentPages>>{};
        final primary = <BundleAttachmentPages>[];
        final loose = <BundleAttachmentPages>[];
        for (final att in doc.attachments) {
          if (att.role == 'primary') {
            primary.add(att);
          } else if (att.role == 'proof' && att.actionItemId != null) {
            byItem.putIfAbsent(att.actionItemId!, () => []).add(att);
          } else {
            loose.add(att);
          }
        }
        primary.sort(
          (a, b) => _roleOrder(a.role).compareTo(_roleOrder(b.role)),
        );
        for (final att in primary) {
          parts.add(_PlannedPart(doc: doc, attachment: att, item: null));
        }
        for (final item in items) {
          final proofs = byItem[item.id] ?? const [];
          for (final att in proofs) {
            parts.add(_PlannedPart(doc: doc, attachment: att, item: item));
          }
        }
        // Proofs pointing at deleted/unknown items must not disappear.
        final known = items.map((e) => e.id).toSet();
        for (final entry in byItem.entries) {
          if (!known.contains(entry.key)) {
            for (final att in entry.value) {
              parts.add(_PlannedPart(doc: doc, attachment: att, item: null));
            }
          }
        }
        loose.sort((a, b) => _roleOrder(a.role).compareTo(_roleOrder(b.role)));
        for (final att in loose) {
          parts.add(_PlannedPart(doc: doc, attachment: att, item: null));
        }
      } else {
        final sorted = [...doc.attachments]
          ..sort((a, b) {
            final c = _roleOrder(a.role).compareTo(_roleOrder(b.role));
            return c != 0 ? c : a.attachmentId.compareTo(b.attachmentId);
          });
        for (final att in sorted) {
          parts.add(_PlannedPart(doc: doc, attachment: att, item: null));
        }
      }
      plans.add(_DocPlan(doc, parts, summaryPages));
    }
    return plans;
  }

  static int _frontPages(List<_DocPlan> plans, BundlePdfOptions options) {
    if (!options.includeTitlePage && !options.includeToc) return 0;
    final count = plans.length;
    final pages = count == 0 ? 1 : (count / _tocRowsPerPage).ceil();
    return pages;
  }

  static Future<BundlePdfResult> build(
    List<BundleDocument> documents,
    BundlePdfOptions options,
    BundleFonts fonts,
  ) async {
    final plans = _plan(documents, options);
    final qualities = <int>{
      options.preset.jpegQuality.clamp(30, 95),
      78,
      64,
      50,
      38,
      28,
    }.toList()..sort((a, b) => b.compareTo(a));
    final maxBytes = options.preset.maxBytes;
    Uint8List? lastBytes;
    var lastPages = 0;
    var lastOutlines = <String>[];
    var lastQuality = qualities.first;

    // Pass 1 uses preset quality. If a mail limit is set and exceeded, lower
    // JPEG quality iteratively until the file fits.
    for (final q in qualities) {
      if (maxBytes != null && lastBytes != null && lastBytes.length <= maxBytes)
        break;
      if (maxBytes == null && lastBytes != null) break;
      final result = await _buildOnce(plans, options, fonts, q);
      lastBytes = result.bytes;
      lastPages = result.pageCount;
      lastOutlines = result.outlineTitles;
      lastQuality = q;
    }

    if (lastBytes == null) {
      throw const BundleExportException(
        'Пакет пуст: добавьте документы с вложениями.',
      );
    }
    if (maxBytes != null && lastBytes.length > maxBytes) {
      throw BundleExportException(
        'Не удалось уложить PDF в лимит ${(maxBytes / 1024 / 1024).toStringAsFixed(0)} МБ даже при минимальном качестве. Уменьшите число документов.',
      );
    }
    return BundlePdfResult(
      bytes: lastBytes,
      pageCount: lastPages,
      outlineTitles: lastOutlines,
      builtWithQuality: lastQuality,
    );
  }

  static Future<BundlePdfResult> _buildOnce(
    List<_DocPlan> plans,
    BundlePdfOptions options,
    BundleFonts fonts,
    int quality,
  ) async {
    final regular = pw.Font.ttf(fonts.regular.buffer.asByteData());
    final bold = pw.Font.ttf(fonts.bold.buffer.asByteData());
    final theme = pw.ThemeData.withFont(base: regular, bold: bold);
    final pdf = pw.Document(
      title: options.title,
      author: 'DocRadar',
      creator: 'DocRadar',
      subject: 'Пакет документов',
      compress: true,
      theme: theme,
    );

    final builtAt = options.builtAt ?? DateTime.now();
    final outlines = <String>[];
    final frontCount = _frontPages(plans, options);

    // Compute the absolute start page for every document.
    final startPages = <String, int>{};
    var cursor = frontCount + 1;
    for (final plan in plans) {
      startPages[plan.doc.id] = cursor;
      cursor += plan.contentPages;
    }

    // Cover + table of contents (опись) with Cyrillic Roboto.
    if (frontCount > 0) {
      final pages = _buildFrontPages(
        plans,
        options,
        fonts,
        startPages,
        builtAt,
        regular,
        bold,
      );
      for (final page in pages) {
        pdf.addPage(page);
      }
    }

    // Content pages.
    for (final plan in plans) {
      final doc = plan.doc;
      var docOutlineAdded = false;
      final docStart = startPages[doc.id] ?? cursor;
      var localPage = 0;

      if (plan.summaryPages > 0) {
        final items = [...doc.actionItems]
          ..sort((a, b) => _compareItemNumber(a.number, b.number));
        final chunks = <List<BundleActionItem>>[];
        if (items.isEmpty) {
          chunks.add(const []);
        } else {
          for (var i = 0; i < items.length; i += _summaryRowsPerPage) {
            chunks.add(
              items.sublist(
                i,
                (i + _summaryRowsPerPage).clamp(0, items.length),
              ),
            );
          }
        }
        for (var c = 0; c < chunks.length; c++) {
          final outline = c == 0
              ? 'Сводная таблица: ${doc.title}'
              : 'Сводная таблица (продолжение ${c + 1})';
          _addPage(
            pdf,
            _summaryPage(doc, chunks[c], c + 1, chunks.length, fonts, options),
            outline,
          );
          outlines.add(outline);
          localPage++;
        }
      }

      for (final part in plan.parts) {
        final att = part.attachment;
        final redactionMap = options.redactions[att.attachmentId] ?? const {};
        for (var i = 0; i < att.pages.length; i++) {
          final zone = redactionMap[i] ?? const <NormalizedRect>[];
          final raster = att.pages[i];
          final pageBytes = zone.isNotEmpty
              ? RedactionRenderer.burn(
                  raster.imageBytes,
                  zone,
                  quality: quality,
                )
              : (quality == options.preset.jpegQuality
                    ? raster.imageBytes
                    : _reencode(raster.imageBytes, quality));

          final pageLabel =
              '${doc.title} — ${att.filename} (стр. ${i + 1}/${att.pages.length})';
          String? outline;
          if (!docOutlineAdded) {
            outline = _docOutline(doc, docStart);
            docOutlineAdded = true;
          } else if (part.item != null && i == 0) {
            outline =
                '${part.item!.number} ${doc.title}: ${part.item!.description}';
            if (outline.length > 120) outline = '${outline.substring(0, 117)}…';
          } else if (part.item == null &&
              i == 0 &&
              att.role == 'proof' &&
              plan.summaryPages > 0) {
            outline = 'Подтверждения: ${att.filename}';
          }
          _addPage(
            pdf,
            _contentPage(
              raster,
              pageBytes,
              options.watermarkText,
              fonts,
              pageLabel,
              _styleFor(part),
            ),
            outline,
          );
          if (outline != null) outlines.add(outline);
          localPage++;
        }
      }
      // A document with no pages still gets a readable placeholder page and a
      // bookmark so that it is visible in the bundle.
      if (localPage == 0) {
        final outline = _docOutline(doc, docStart);
        _addPage(pdf, _emptyDocPage(doc, fonts, quality, options), outline);
        outlines.add(outline);
      }
    }

    final bytes = Uint8List.fromList(await pdf.save());
    return BundlePdfResult(
      bytes: bytes,
      pageCount: cursor - 1,
      outlineTitles: outlines,
      builtWithQuality: quality,
    );
  }

  /// Adds a page and, when [outlineTitle] is provided, a bookmark pointing at it.
  static void _addPage(pw.Document pdf, pw.Page page, String? outlineTitle) {
    pdf.addPage(page);
    if (outlineTitle == null || outlineTitle.trim().isEmpty) return;
    final pdfPage = pdf.document.pdfPageList.pages.last;
    final outline = PdfOutline(
      pdf.document,
      title: outlineTitle,
      page: pdfPage,
    );
    outline.dest = pdfPage;
    pdf.document.outline.add(outline);
  }

  static String _docOutline(BundleDocument doc, int startPage) {
    final number = (doc.docNumber ?? '').isEmpty ? '' : ' № ${doc.docNumber}';
    return '${doc.title}$number — стр. $startPage';
  }

  static String _styleFor(_PlannedPart part) {
    if (part.item == null) return '';
    return '${part.item!.number} ${part.item!.description}';
  }

  static List<pw.Page> _buildFrontPages(
    List<_DocPlan> plans,
    BundlePdfOptions options,
    BundleFonts fonts,
    Map<String, int> startPages,
    DateTime builtAt,
    pw.Font regular,
    pw.Font bold,
  ) {
    final pages = <pw.Page>[];
    final chunks = <List<_DocPlan>>[];
    if (plans.isEmpty) {
      chunks.add(const []);
    } else {
      for (var i = 0; i < plans.length; i += _tocRowsPerPage) {
        chunks.add(
          plans.sublist(i, (i + _tocRowsPerPage).clamp(0, plans.length)),
        );
      }
    }
    final totalDocs = plans.length;
    final totalPages = plans.fold<int>(0, (s, p) => s + p.contentPages);
    for (var c = 0; c < chunks.length; c++) {
      final chunk = chunks[c];
      pages.add(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(36, 34, 36, 32),
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (c == 0) ...[
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'DOCRADAR',
                      style: pw.TextStyle(
                        font: bold,
                        fontSize: 11,
                        letterSpacing: 2.2,
                        color: PdfColors.blueGrey700,
                      ),
                    ),
                    pw.Text(
                      formatDateLongRu(builtAt),
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 10,
                        color: PdfColors.blueGrey600,
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 14),
                pw.Container(height: 3, width: 64, color: PdfColors.teal700),
                pw.SizedBox(height: 14),
                pw.Text(
                  options.title,
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 24,
                    color: PdfColors.blueGrey900,
                  ),
                ),
                pw.SizedBox(height: 5),
                pw.Text(
                  'ОПИСЬ ПАКЕТА ДОКУМЕНТОВ',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 11,
                    letterSpacing: 1.4,
                    color: PdfColors.teal700,
                  ),
                ),
                pw.SizedBox(height: 14),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.blueGrey50,
                    borderRadius: pw.BorderRadius.circular(4),
                    border: pw.Border.all(color: PdfColors.blueGrey100),
                  ),
                  child: pw.Row(
                    children: [
                      _metaCell('Документов', '$totalDocs', regular, bold),
                      _metaCell(
                        'Страниц',
                        '${totalPages + plans.fold<int>(0, (s, p) => s + 0)}',
                        regular,
                        bold,
                      ),
                      _metaCell('Сборка', formatDate(builtAt), regular, bold),
                      _metaCell(
                        'Хранилище',
                        options.vaultLabel.isEmpty
                            ? 'Локальное'
                            : options.vaultLabel,
                        regular,
                        bold,
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 18),
              ] else ...[
                pw.Text(
                  '${options.title} — продолжение описи',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 15,
                    color: PdfColors.blueGrey900,
                  ),
                ),
                pw.SizedBox(height: 14),
              ],
              pw.Table(
                columnWidths: const {
                  0: pw.FixedColumnWidth(28),
                  1: pw.FlexColumnWidth(),
                  2: pw.FixedColumnWidth(72),
                },
                children: [
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(
                      color: PdfColors.blueGrey800,
                    ),
                    children: [
                      _headerCell('№', bold),
                      _headerCell('Документ, реквизиты', bold),
                      _headerCell('Страницы', bold, alignRight: true),
                    ],
                  ),
                  if (chunk.isEmpty)
                    pw.TableRow(
                      children: [
                        _bodyCell('—', regular),
                        _bodyCell(
                          'В пакет не добавлены документы с вложениями.',
                          regular,
                        ),
                        _bodyCell('—', regular, alignRight: true),
                      ],
                    ),
                  for (var i = 0; i < chunk.length; i++)
                    _tocRow(
                      c + i + 1,
                      chunk[i].doc,
                      startPages[chunk[i].doc.id] ?? 0,
                      chunk[i].contentPages,
                      i.isEven,
                      regular,
                      bold,
                    ),
                ],
              ),
              pw.Spacer(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Документ сформирован локально в DocRadar. Защита и целостность обеспечиваются шифрованием AES-256-GCM.',
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 8,
                      color: PdfColors.blueGrey500,
                    ),
                  ),
                  pw.Text(
                    'Стр. ${c + 1}',
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 8,
                      color: PdfColors.blueGrey500,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return pages;
  }

  static pw.Widget _metaCell(
    String label,
    String value,
    pw.Font regular,
    pw.Font bold,
  ) => pw.Expanded(
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label.toUpperCase(),
          style: pw.TextStyle(
            font: regular,
            fontSize: 7,
            letterSpacing: 0.8,
            color: PdfColors.blueGrey500,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          value,
          style: pw.TextStyle(
            font: bold,
            fontSize: 11,
            color: PdfColors.blueGrey900,
          ),
          maxLines: 1,
          overflow: pw.TextOverflow.clip,
        ),
      ],
    ),
  );

  static pw.Widget _headerCell(
    String text,
    pw.Font bold, {
    bool alignRight = false,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
    child: pw.Text(
      text,
      textAlign: alignRight ? pw.TextAlign.right : pw.TextAlign.left,
      style: pw.TextStyle(font: bold, fontSize: 8.5, color: PdfColors.white),
    ),
  );

  static pw.Widget _bodyCell(
    String text,
    pw.Font regular, {
    bool alignRight = false,
    bool bold = false,
    pw.Font? boldFont,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
    child: pw.Text(
      text,
      textAlign: alignRight ? pw.TextAlign.right : pw.TextAlign.left,
      style: pw.TextStyle(
        font: bold && boldFont != null ? boldFont : regular,
        fontSize: 8.8,
        color: PdfColors.blueGrey900,
      ),
    ),
  );

  static pw.TableRow _tocRow(
    int index,
    BundleDocument doc,
    int startPage,
    int count,
    bool shaded,
    pw.Font regular,
    pw.Font bold,
  ) {
    final requisites = <String>[
      if ((doc.docNumber ?? '').isNotEmpty) '№ ${doc.docNumber}',
      if (doc.issueDate != null) 'от ${formatDate(doc.issueDate)}',
      if (doc.dueDate != null) 'срок до ${formatDate(doc.dueDate)}',
      if ((doc.category ?? '').isNotEmpty) doc.category!,
    ].join(' • ');
    final pagesText = count <= 0
        ? '—'
        : (count == 1 ? '$startPage' : '$startPage–${startPage + count - 1}');
    return pw.TableRow(
      decoration: pw.BoxDecoration(
        color: shaded ? PdfColors.blueGrey50 : PdfColors.white,
      ),
      children: [
        _bodyCell('$index', regular),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                doc.title,
                style: pw.TextStyle(
                  font: bold,
                  fontSize: 9.4,
                  color: PdfColors.blueGrey900,
                ),
              ),
              if (requisites.isNotEmpty) ...[
                pw.SizedBox(height: 2),
                pw.Text(
                  requisites,
                  style: pw.TextStyle(
                    font: regular,
                    fontSize: 7.8,
                    color: PdfColors.blueGrey600,
                  ),
                ),
              ],
            ],
          ),
        ),
        _bodyCell(pagesText, regular, alignRight: true),
      ],
    );
  }

  static pw.Page _summaryPage(
    BundleDocument doc,
    List<BundleActionItem> items,
    int part,
    int parts,
    BundleFonts fonts,
    BundlePdfOptions options,
  ) {
    final regular = pw.Font.ttf(fonts.regular.buffer.asByteData());
    final bold = pw.Font.ttf(fonts.bold.buffer.asByteData());
    final done = doc.actionItems.where((i) => i.status == 'done').length;
    return pw.Page(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(28),
      build: (context) => pw.Stack(
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'СВОДНАЯ ТАБЛИЦА ИСПОЛНЕНИЯ ПРЕДПИСАНИЯ',
                style: pw.TextStyle(
                  font: bold,
                  fontSize: 9,
                  letterSpacing: 1.1,
                  color: PdfColors.teal700,
                ),
              ),
              pw.SizedBox(height: 5),
              pw.Text(
                '${doc.title}${(doc.docNumber ?? '').isNotEmpty ? ' № ${doc.docNumber}' : ''}',
                style: pw.TextStyle(
                  font: bold,
                  fontSize: 17,
                  color: PdfColors.blueGrey900,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                [
                  if ((doc.issuer ?? '').isNotEmpty) 'Орган: ${doc.issuer}',
                  if ((doc.ownerName ?? '').isNotEmpty)
                    'Объект: ${doc.ownerName}',
                  if (doc.dueDate != null)
                    'Общий срок: ${formatDate(doc.dueDate)}',
                  'Исполнено: $done из ${doc.actionItems.length}',
                  if (parts > 1) 'Лист $part из $parts',
                ].join('   •   '),
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 9,
                  color: PdfColors.blueGrey600,
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Table(
                columnWidths: const {
                  0: pw.FixedColumnWidth(52),
                  1: pw.FlexColumnWidth(),
                  2: pw.FixedColumnWidth(105),
                  3: pw.FixedColumnWidth(68),
                  4: pw.FixedColumnWidth(72),
                },
                children: [
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(
                      color: PdfColors.blueGrey800,
                    ),
                    children: [
                      _headerCell('Пункт', bold),
                      _headerCell('Требование', bold),
                      _headerCell('Ответственный', bold),
                      _headerCell('Срок', bold),
                      _headerCell('Статус', bold),
                    ],
                  ),
                  if (items.isEmpty)
                    pw.TableRow(
                      children: [
                        _bodyCell('—', regular),
                        _bodyCell('Пункты не добавлены', regular),
                        _bodyCell('—', regular),
                        _bodyCell('—', regular),
                        _bodyCell('—', regular),
                      ],
                    ),
                  for (var i = 0; i < items.length; i++)
                    pw.TableRow(
                      decoration: pw.BoxDecoration(
                        color: i.isEven
                            ? PdfColors.blueGrey50
                            : PdfColors.white,
                      ),
                      children: [
                        _bodyCell(items[i].number, regular),
                        _bodyCell(items[i].description, regular),
                        _bodyCell(items[i].assignee ?? '—', regular),
                        _bodyCell(formatDate(items[i].dueDate), regular),
                        _bodyCell(_itemStatusRu(items[i].status), regular),
                      ],
                    ),
                ],
              ),
            ],
          ),
          WatermarkPainter.overlay(options.watermarkText, bold),
        ],
      ),
    );
  }

  static String _itemStatusRu(String status) => switch (status) {
    'done' => 'Исполнено',
    'in_progress' => 'В работе',
    _ => 'Ожидает',
  };

  static pw.Page _contentPage(
    RasterPage raster,
    Uint8List bytes,
    String watermarkText,
    BundleFonts fonts,
    String label,
    String proofCaption,
  ) {
    final regular = pw.Font.ttf(fonts.regular.buffer.asByteData());
    final bold = pw.Font.ttf(fonts.bold.buffer.asByteData());
    final portrait = raster.height >= raster.width;
    final format = portrait ? PdfPageFormat.a4 : PdfPageFormat.a4.landscape;
    return pw.Page(
      pageFormat: format,
      margin: const pw.EdgeInsets.fromLTRB(20, 20, 20, 24),
      build: (context) => pw.Stack(
        fit: pw.StackFit.expand,
        children: [
          pw.Column(
            children: [
              pw.Expanded(
                child: pw.Center(
                  child: pw.Image(
                    pw.MemoryImage(bytes),
                    fit: pw.BoxFit.contain,
                  ),
                ),
              ),
              pw.SizedBox(height: 5),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      label,
                      maxLines: 1,
                      overflow: pw.TextOverflow.clip,
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 7.2,
                        color: PdfColors.blueGrey500,
                      ),
                    ),
                  ),
                  if (proofCaption.isNotEmpty)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(left: 8),
                      child: pw.Text(
                        proofCaption.length > 70
                            ? '${proofCaption.substring(0, 67)}…'
                            : proofCaption,
                        style: pw.TextStyle(
                          font: bold,
                          fontSize: 7.2,
                          color: PdfColors.teal700,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          WatermarkPainter.overlay(watermarkText, bold),
        ],
      ),
    );
  }

  static pw.Page _emptyDocPage(
    BundleDocument doc,
    BundleFonts fonts,
    int quality,
    BundlePdfOptions options,
  ) {
    final image = Uint8List.fromList(
      img.encodeJpg(
        img.Image(width: 16, height: 16)..clear(img.ColorRgb8(245, 247, 250)),
        quality: 80,
      ),
    );
    final page = _contentPage(
      RasterPage(imageBytes: image, width: 16, height: 16),
      image,
      options.watermarkText,
      fonts,
      '${doc.title} — вложение отсутствует',
      '',
    );
    return page;
  }

  static Uint8List _reencode(Uint8List bytes, int quality) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return bytes;
    return Uint8List.fromList(img.encodeJpg(decoded, quality: quality));
  }
}

/// Async wrapper for callers that don't need to control the isolate manually.
Future<BundlePdfResult> buildBundlePdfInBackground(BundlePdfRequest request) =>
    Isolate.run(() => buildBundlePdfIsolate(request));

/// Helper for callers that want to write directly from a background isolate.
Future<BundlePdfResult> writeBundlePdf(
  String path,
  BundlePdfRequest request,
) async {
  final result = await buildBundlePdfIsolate(request);
  await File(path).writeAsBytes(result.bytes, flush: true);
  return result;
}
