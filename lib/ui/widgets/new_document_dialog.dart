import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../core/import/eml_parser.dart';
import '../../core/templates/template_defaults.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';

/// Russian-locale date picker helper.
Future<DateTime?> pickDateRu(
  BuildContext context, {
  DateTime? initial,
  String? helpText,
  String? cancelText,
}) async {
  final now = DateTime.now();
  final first = DateTime(1990);
  final last = DateTime(now.year + 40);
  var start = initial ?? dateOnly(now);
  if (start.isBefore(first)) start = first;
  if (start.isAfter(last)) start = last;
  return showDatePicker(
    context: context,
    initialDate: start,
    firstDate: first,
    lastDate: last,
    helpText: helpText ?? 'Выберите дату',
    cancelText: cancelText ?? 'Отмена',
    confirmText: 'Выбрать',
    locale: const Locale('ru'),
  );
}

const docTypeOptions = <String, String>{
  'standard': 'Документ со сроком',
  'prescription': 'Предписание',
  'correspondence': 'Письмо / запрос',
  'contract': 'Договор / контракт',
  'recurring': 'Периодический регламент',
};

/// Compact "new document" dialog used from the dashboard and registry. Optionally
/// pre-fills the owner and document type (used when creating a document from an
/// empty Control Matrix cell).
Future<DocumentView?> showNewDocumentDialog(
  BuildContext context, {
  String? initialOwner,
  String? initialDocType,
  String? initialFolderId,
  bool initialArchived = false,
  String? initialWorkspaceId,
}) {
  return showDialog<DocumentView>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 760),
        child: _NewDocumentForm(
          initialOwner: initialOwner,
          initialDocType: initialDocType,
          initialFolderId: initialFolderId,
          initialArchived: initialArchived,
          initialWorkspaceId: initialWorkspaceId,
        ),
      ),
    ),
  );
}

class _NewDocumentForm extends StatefulWidget {
  const _NewDocumentForm({
    this.initialOwner,
    this.initialDocType,
    this.initialFolderId,
    this.initialArchived = false,
    this.initialWorkspaceId,
  });

  final String? initialOwner;
  final String? initialDocType;
  final String? initialFolderId;
  final bool initialArchived;
  final String? initialWorkspaceId;

  @override
  State<_NewDocumentForm> createState() => _NewDocumentFormState();
}

class _NewDocumentFormState extends State<_NewDocumentForm> {
  final _title = TextEditingController();
  final _number = TextEditingController();
  final _issuer = TextEditingController();
  final _owner = TextEditingController();
  final _category = TextEditingController();
  final _location = TextEditingController();
  final _cost = TextEditingController();
  final _notes = TextEditingController();
  String _docType = 'standard';
  String _currency = 'RUB';
  String? _templateId;
  String? _recurrenceRule;
  String? _folderId;
  String? _workspaceId;
  late bool _isArchived;
  DateTime? _issueDate;
  DateTime? _dueDate;
  String? _error;
  bool _saving = false;
  bool _emlDragOver = false;
  String? _emlFilename;
  List<EmlAttachment> _pendingEmlAttachments = const [];

  @override
  void initState() {
    super.initState();
    final owner = widget.initialOwner?.trim() ?? '';
    if (owner.isNotEmpty) _owner.text = owner;
    final type = widget.initialDocType?.trim() ?? '';
    if (type.isNotEmpty) _docType = type;
    _folderId = widget.initialFolderId;
    _workspaceId = widget.initialWorkspaceId;
    _isArchived = widget.initialArchived || widget.initialFolderId != null;
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _number,
      _issuer,
      _owner,
      _category,
      _location,
      _cost,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _applyTemplate(CardTemplate? tpl) {
    setState(() {
      _templateId = tpl?.id;
      if (tpl == null) return;
      _docType = tpl.docType;
      _category.text = tpl.category;
      _recurrenceRule = tpl.recurrenceRule;
      if (tpl.estimatedCost != null)
        _cost.text = tpl.estimatedCost!.round().toString();
      if (_title.text.trim().isEmpty &&
          tpl.titleHint.isNotEmpty &&
          !tpl.titleHint.startsWith('Например')) {
        _title.text = tpl.titleHint;
      }
    });
  }

  Future<void> _applyEmlBytes(String filename, List<int> rawBytes) async {
    try {
      final msg = EmlParser.parse(Uint8List.fromList(rawBytes));
      final fields = EmlParser.toDocumentFields(msg);
      final title = (fields['title'] as String? ?? '').trim();
      final issuer = (fields['issuer'] as String? ?? '').trim();
      final issueDate = fields['issueDate'] as DateTime?;
      final notes = (fields['notes'] as String? ?? '').trim();
      if (!mounted) return;
      setState(() {
        _docType = 'correspondence';
        if (title.isNotEmpty) _title.text = title;
        if (issuer.isNotEmpty) _issuer.text = issuer;
        if (issueDate != null) _issueDate = issueDate;
        if (notes.isNotEmpty) _notes.text = notes;
        _emlFilename = filename;
        _pendingEmlAttachments = msg.attachments;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Не удалось разобрать письмо .eml: $e');
      }
    }
  }

  Future<void> _pickEmlFile() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['eml'],
    );
    if (picked.isEmpty) return;
    final f = picked.first;
    final bytes = f.path != null && File(f.path!).existsSync()
        ? await File(f.path!).readAsBytes()
        : await f.readAsBytes();
    await _applyEmlBytes(f.name, bytes);
  }

  Future<void> _save() async {
    final controller = AppScope.read(context);
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Укажите название документа.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final workspaceId =
          _workspaceId ??
          (controller.workspaces.isEmpty
              ? null
              : controller.workspaces.first.id);
      final draft = DocumentDraft(
        workspaceId: workspaceId,
        folderId: _folderId,
        isArchived: _isArchived,
        archivedAt: _isArchived ? DateTime.now() : null,
        statusOverride: _isArchived ? 'archived' : null,
        docType: _docType,
        title: _title.text.trim(),
        docNumber: _number.text.trim(),
        issuer: _issuer.text.trim(),
        ownerName: _owner.text.trim(),
        category: _category.text.trim(),
        physicalLocation: _location.text.trim(),
        notes: _notes.text.trim(),
        issueDate: _issueDate,
        dueDate: _dueDate,
        recurrenceRule: _recurrenceRule,
        estimatedCost: double.tryParse(
          _cost.text.replaceAll(',', '.').replaceAll(' ', ''),
        ),
        currency: _currency,
      );
      final view = await controller.repo.createDocument(draft);
      if (_pendingEmlAttachments.isNotEmpty) {
        String? parentId;
        final sigs = <EmlAttachment>[];
        for (final att in _pendingEmlAttachments) {
          final lower = att.filename.toLowerCase();
          if (lower.endsWith('.sig') || lower.endsWith('.p7s')) {
            sigs.add(att);
            continue;
          }
          final stored = await controller.repo.addAttachmentBytes(
            view.id,
            att.bytes,
            filename: att.filename,
            mimeType: att.mimeType,
            role: 'primary',
          );
          if (stored.attachment != null && controller.settings.ocrAutoOnImport) {
            parentId ??= stored.attachment!.id;
            unawaited(controller.runOcrForAttachment(stored.attachment!.id));
          } else if (stored.attachment != null) {
            parentId ??= stored.attachment!.id;
          }
        }
        for (final sig in sigs) {
          await controller.repo.addAttachmentBytes(
            view.id,
            sig.bytes,
            filename: sig.filename,
            mimeType: sig.mimeType,
            role: 'signature',
            parentAttachmentId: parentId,
          );
        }
      }
      await controller.refresh();
      if (mounted) Navigator.of(context).pop(view);
    } catch (e) {
      if (mounted) setState(() => _error = 'Не удалось создать документ: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final templates = controller.templates;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Новый документ',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              TextButton.icon(
                key: const Key('new-doc-pick-eml'),
                onPressed: _saving ? null : _pickEmlFile,
                icon: const Icon(Icons.mail_outline_rounded, size: 17),
                label: const Text('Из .eml'),
              ),
              IconButton(
                tooltip: 'Закрыть',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        if (_emlFilename != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: const Icon(Icons.mark_email_read_outlined, size: 16),
                label: Text(
                  'Письмо: $_emlFilename · вложений: ${_pendingEmlAttachments.length}',
                ),
                onDeleted: () => setState(() {
                  _emlFilename = null;
                  _pendingEmlAttachments = const [];
                }),
              ),
            ),
          ),
        const Divider(),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth <= 560;
                final docTypeField = DropdownButtonFormField<String>(
                  initialValue: _docType,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Тип документа',
                    prefixIcon: Icon(Icons.category_outlined, size: 18),
                  ),
                  items: [
                    for (final e in docTypeOptions.entries)
                      DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => _docType = v ?? 'standard'),
                );
                final categoryField = TextField(
                  controller: _category,
                  decoration: const InputDecoration(
                    labelText: 'Категория',
                    prefixIcon: Icon(Icons.label_outline_rounded, size: 18),
                  ),
                );
                final numberField = TextField(
                  controller: _number,
                  decoration: const InputDecoration(labelText: '№ документа'),
                );
                final ownerField = TextField(
                  controller: _owner,
                  decoration: const InputDecoration(
                    labelText: 'Владелец / ответственный',
                  ),
                );
                final issuerField = TextField(
                  controller: _issuer,
                  decoration: const InputDecoration(
                    labelText: 'Орган / контрагент',
                  ),
                );
                final locationField = TextField(
                  controller: _location,
                  decoration: const InputDecoration(
                    labelText: 'Место хранения оригинала',
                  ),
                );
                final issueDateField = _DateField(
                  label: 'Дата выдачи',
                  value: _issueDate,
                  onChanged: (d) => setState(() => _issueDate = d),
                );
                final dueDateField = _DateField(
                  label: 'Срок / до',
                  value: _dueDate,
                  onChanged: (d) => setState(() => _dueDate = d),
                );
                final costField = Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _cost,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Оценочная стоимость',
                          prefixIcon: Icon(Icons.payments_outlined, size: 18),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: _currency,
                      items: const [
                        DropdownMenuItem(value: 'RUB', child: Text('₽ RUB')),
                        DropdownMenuItem(value: 'USD', child: Text('\$ USD')),
                        DropdownMenuItem(value: 'EUR', child: Text('€ EUR')),
                        DropdownMenuItem(value: 'KZT', child: Text('₸ KZT')),
                        DropdownMenuItem(value: 'CNY', child: Text('¥ CNY')),
                        DropdownMenuItem(value: 'BYN', child: Text('Br BYN')),
                      ],
                      onChanged: (v) => setState(() => _currency = v ?? 'RUB'),
                    ),
                  ],
                );
                final activeWorkspaceId =
                    _workspaceId ?? controller.workspaces.firstOrNull?.id;
                final workspaceFolders = controller.archiveFolders
                    .where(
                      (f) =>
                          f.isDeleted == 0 &&
                          (activeWorkspaceId == null ||
                              f.workspaceId == activeWorkspaceId),
                    )
                    .toList();
                final folderField = DropdownButtonFormField<String?>(
                  initialValue:
                      _folderId != null &&
                          workspaceFolders.any((f) => f.id == _folderId)
                      ? _folderId
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Папка архива',
                    prefixIcon: Icon(Icons.folder_outlined, size: 18),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Без папки / на Радар'),
                    ),
                    for (final f in workspaceFolders)
                      DropdownMenuItem<String?>(
                        value: f.id,
                        child: Text(
                          controller.archiveFolderPath(f.id) ?? f.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _folderId = v;
                    if (v != null) _isArchived = true;
                  }),
                );
                final workspaceField = controller.workspaces.length > 1
                    ? DropdownButtonFormField<String>(
                        initialValue: activeWorkspaceId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Пространство',
                          prefixIcon: Icon(Icons.workspaces_outline, size: 18),
                        ),
                        items: [
                          for (final w in controller.workspaces)
                            DropdownMenuItem(
                              value: w.id,
                              child: Text(
                                w.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() {
                          _workspaceId = v;
                          _folderId = null;
                        }),
                      )
                    : null;
                Widget pair(Widget a, Widget b) {
                  if (narrow) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [a, const SizedBox(height: 12), b],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: a),
                      const SizedBox(width: 10),
                      Expanded(child: b),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (templates.isNotEmpty) ...[
                      DropdownButtonFormField<String?>(
                        initialValue: _templateId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Шаблон карточки',
                          prefixIcon: Icon(
                            Icons.auto_awesome_outlined,
                            size: 18,
                          ),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Без шаблона'),
                          ),
                          for (final t in templates)
                            DropdownMenuItem<String?>(
                              value: t.id,
                              child: Text(
                                '${t.name} · ${docTypeTitle(t.docType)}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => _applyTemplate(
                          v == null
                              ? null
                              : templates.where((t) => t.id == v).firstOrNull,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _title,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Название *',
                        prefixIcon: Icon(Icons.title_rounded, size: 18),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (workspaceField != null) ...[
                      workspaceField,
                      const SizedBox(height: 12),
                    ],
                    pair(folderField, docTypeField),
                    const SizedBox(height: 12),
                    categoryField,
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _isArchived,
                      onChanged: (v) => setState(() {
                        _isArchived = v ?? false;
                        if (_isArchived && _folderId == null) {
                          _dueDate = null;
                        }
                      }),
                      title: const Text('Сразу в Архив (скрыть с Радара)'),
                      subtitle: const Text(
                        'Для бессрочных документов и хранения вне контроля сроков',
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                    const SizedBox(height: 4),
                    pair(numberField, ownerField),
                    const SizedBox(height: 12),
                    pair(issuerField, locationField),
                    const SizedBox(height: 12),
                    pair(issueDateField, dueDateField),
                    const SizedBox(height: 12),
                    if (narrow)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          costField,
                          if (_recurrenceRule != null) ...[
                            const SizedBox(height: 12),
                            const Align(
                              alignment: Alignment.centerLeft,
                              child: Chip(
                                avatar: Icon(Icons.autorenew_rounded, size: 16),
                                label: Text('Периодический'),
                              ),
                            ),
                          ],
                        ],
                      )
                    else
                      Row(
                        children: [
                          Expanded(child: costField),
                          if (_recurrenceRule != null) ...[
                            const SizedBox(width: 10),
                            const Chip(
                              avatar: Icon(Icons.autorenew_rounded, size: 16),
                              label: Text('Периодический'),
                            ),
                          ],
                        ],
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _notes,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Примечание',
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: theme.colorScheme.error,
                            fontSize: 13,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                child: const Text('Отмена'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_rounded, size: 18),
                label: const Text('Создать'),
              ),
            ],
          ),
        ),
      ],
    );
    if (kIsWeb) return body;
    return DropTarget(
      onDragEntered: (_) => setState(() => _emlDragOver = true),
      onDragExited: (_) => setState(() => _emlDragOver = false),
      onDragDone: (details) async {
        setState(() => _emlDragOver = false);
        for (final item in details.files) {
          if (item.name.toLowerCase().endsWith('.eml')) {
            final bytes = await item.readAsBytes();
            await _applyEmlBytes(item.name, bytes);
            break;
          }
        }
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: _emlDragOver
              ? Border.all(color: theme.colorScheme.primary, width: 2)
              : null,
        ),
        child: body,
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final d = await pickDateRu(context, initial: value, helpText: label);
        if (d != null) onChanged(d);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.event_rounded, size: 18),
          suffixIcon: value == null
              ? null
              : GestureDetector(
                  onTap: () => onChanged(null),
                  child: const Icon(Icons.close_rounded, size: 16),
                ),
        ),
        child: Text(
          value == null ? 'Не задано' : formatDate(value),
          style: TextStyle(
            color: value == null
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : null,
          ),
        ),
      ),
    );
  }
}
