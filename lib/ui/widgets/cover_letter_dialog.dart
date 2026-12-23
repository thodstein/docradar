import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../core/documents/cover_letter_generator.dart';
import '../../core/utils/clipboard_guard.dart';
import '../../data/models.dart';
import 'common.dart';
import 'pickers.dart';

/// Editable cover letter / petition generator for prescriptions and incoming
/// letters (E3.2): placeholders are substituted from the card, executed items
/// and attached proof files; the result can be copied or saved as TXT/PDF.
class CoverLetterDialog extends StatefulWidget {
  const CoverLetterDialog({super.key, required this.view});

  final DocumentView view;

  @override
  State<CoverLetterDialog> createState() => _CoverLetterDialogState();
}

class _CoverLetterDialogState extends State<CoverLetterDialog> {
  final _template = TextEditingController(
    text: CoverLetterGenerator.defaultTemplate,
  );
  final _addressee = TextEditingController();
  bool _busy = false;
  bool _copied = false;

  @override
  void dispose() {
    _template.dispose();
    _addressee.dispose();
    super.dispose();
  }

  String _render() {
    final controller = AppScope.read(context);
    final ctx = controller.coverLetterContextFor(
      widget.view,
      addressee: _addressee.text.trim(),
      template: _template.text,
    );
    return CoverLetterGenerator.render(_template.text, ctx);
  }

  Future<void> _copy() async {
    await ClipboardGuard.copy(_render());
    if (mounted) setState(() => _copied = true);
  }

  Future<void> _saveTxt() async {
    final text = _render();
    final ok = await saveBytesInteractive(
      fileName: 'Сопроводительное_письмо.txt',
      bytes: Uint8List.fromList(utf8.encode(text)),
      mimeType: 'text/plain; charset=utf-8',
      dialogTitle: 'Сохранить сопроводительное письмо (TXT)',
    );
    if (ok && mounted) showSnack(context, 'Текст письма сохранён.');
  }

  Future<void> _savePdf() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final text = _render();
      final bytes = await CoverLetterGenerator.buildPdf(text);
      final ok = await saveBytesInteractive(
        fileName: 'Сопроводительное_письмо.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Сохранить сопроводительное письмо (PDF)',
      );
      if (ok && mounted) showSnack(context, 'PDF письма сохранён.');
    } catch (_) {
      if (mounted) {
        showSnack(context, 'Не удалось сформировать PDF письма.', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = _render();
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.mail_outline_rounded, size: 22),
          SizedBox(width: 8),
          Expanded(child: Text('Сопроводительное письмо / ходатайство')),
        ],
      ),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Шаблон редактируется. Плейсхолдеры: {number}, {date}, {issuer}, {title}, {owner}, {due_date}, {today}, {executed_items}, {attachments}, {addressee}.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _addressee,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Адресат (необязательно)',
                  prefixIcon: Icon(Icons.person_outline_rounded, size: 19),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _template,
                onChanged: (_) => setState(() {}),
                minLines: 6,
                maxLines: 10,
                style: const TextStyle(
                  fontFamily: 'DocRadarMono',
                  fontSize: 12.5,
                ),
                decoration: const InputDecoration(
                  labelText: 'Шаблон письма',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Предпросмотр',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: SelectableText(
                  preview,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _copy,
          icon: Icon(
            _copied ? Icons.check_rounded : Icons.copy_rounded,
            size: 17,
          ),
          label: Text(_copied ? 'Скопировано' : 'Копировать'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _saveTxt,
          icon: const Icon(Icons.description_outlined, size: 17),
          label: const Text('TXT'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _savePdf,
          icon: _busy
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.picture_as_pdf_outlined, size: 17),
          label: const Text('PDF'),
        ),
      ],
    );
  }
}
