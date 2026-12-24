import 'dart:io' show Platform;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../app/scope.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/utils/dr_date.dart';
import '../../../../ui/widgets/step_up_auth.dart';
import '../../../../data/models.dart';
import '../../../../ui/widgets/common.dart';

class _InventoryBarcodeDialog extends StatefulWidget {
  const _InventoryBarcodeDialog();

  @override
  State<_InventoryBarcodeDialog> createState() =>
      _InventoryBarcodeDialogState();
}

class _InventoryBarcodeDialogState extends State<_InventoryBarcodeDialog> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [
      BarcodeFormat.qrCode,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.code93,
      BarcodeFormat.ean13,
      BarcodeFormat.dataMatrix,
    ],
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Сканирование инвентарного кода'),
      content: SizedBox(
        width: 340,
        height: 340,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              if (_handled) return;
              for (final barcode in capture.barcodes) {
                final raw = barcode.rawValue;
                if (raw != null && raw.trim().isNotEmpty) {
                  _handled = true;
                  Navigator.pop(context, raw);
                  return;
                }
              }
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
      ],
    );
  }
}

const physicalStatusLabels = <String, String>{
  'unknown': 'Не указано',
  'on_hand': 'Есть на руках',
  'handed_over': 'Передан (кому-то)',
  'digital_only': 'Только электронный (ЭДО / скан)',
  'lost': 'Утерян',
};

/// Physical Location Tracker + Retention + Legal Hold block for a document.
class PhysicalLocationCard extends StatefulWidget {
  const PhysicalLocationCard({super.key, required this.view});
  final DocumentView view;

  @override
  State<PhysicalLocationCard> createState() => _PhysicalLocationCardState();
}

class _PhysicalLocationCardState extends State<PhysicalLocationCard> {
  late final TextEditingController _location;
  late final TextEditingController _inventory;
  late String _status;
  DateTime? _retention;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _location = TextEditingController();
    _inventory = TextEditingController();
    _load(widget.view);
  }

  @override
  void didUpdateWidget(covariant PhysicalLocationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.view.id != widget.view.id ||
        oldWidget.view.doc.updatedAt != widget.view.doc.updatedAt) {
      _load(widget.view);
    }
  }

  void _load(DocumentView v) {
    _status = v.doc.physicalStatus;
    if (!physicalStatusLabels.containsKey(_status)) _status = 'unknown';
    _location.text = v.doc.physicalLocation ?? '';
    _inventory.text = v.doc.inventoryCode ?? '';
    _retention = msToDate(v.doc.retentionUntil);
  }

  @override
  void dispose() {
    _location.dispose();
    _inventory.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final controller = AppScope.read(context);
    if (controller.busy) return;
    setState(() => _saving = true);
    try {
      final latest = await controller.repo.loadView(widget.view.id);
      if (latest == null) return;
      final draft = controller.repo
          .draftFromView(latest)
          .copyWith(
            physicalStatus: _status,
            inventoryCode: _inventory.text.trim(),
            retentionUntil: _retention,
            clearRetention: _retention == null,
          );
      // `physicalLocation` is not nullable in copyWith for clearing; update
      // via repository patch when empty is desired.
      await controller.repo.updateDocument(widget.view.id, draft);
      await controller.repo.patchDocument(
        widget.view.id,
        DocumentsCompanion(
          physicalLocation: Value(
            _location.text.trim().isEmpty ? null : _location.text.trim(),
          ),
        ),
        auditEvent: 'physical_location_changed',
      );
      await controller.refresh();
      if (mounted) showSnack(context, 'Данные бумажного оригинала сохранены.');
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Не удалось сохранить: $e', error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleLegalHold(bool locked) async {
    final controller = AppScope.read(context);
    if (!locked) {
      final verified = await requestStepUp(
        context,
        reason: 'Подтвердите личность, чтобы снять Legal Hold',
        title: 'Снять Legal Hold',
        message: 'Снятие Legal Hold разрешает удаление и правку вложений. Подтвердите биометрией или мастер-паролем.',
      );
      if (!verified || !mounted) return;
      final ok = await controller.setDocumentLegalHold(
        widget.view.id,
        false,
        stepUpVerified: true,
      );
      if (!mounted) return;
      if (!ok) {
        showSnack(context, 'Не удалось снять Legal Hold.', error: true);
      } else {
        showSnack(context, 'Legal Hold снят.');
      }
      return;
    }
    final ok = await controller.setDocumentLegalHold(widget.view.id, true);
    if (mounted && ok) {
      showSnack(
        context,
        'Legal Hold включён: удаление и правка вложений заблокированы.',
      );
    }
  }

  Future<void> _scanInventoryCode() async {
    if (!Platform.isAndroid) return;
    final raw = await showDialog<String>(
      context: context,
      builder: (_) => const _InventoryBarcodeDialog(),
    );
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    setState(() => _inventory.text = raw.trim());
  }

  Future<void> _pickRetention() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _retention ?? DateTime(now.year + 5, now.month, now.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => _retention = picked);
  }

  void _presetRetention(int? years) {
    final now = DateTime.now();
    setState(() {
      _retention = years == null
          ? null
          : DateTime(now.year + years, now.month, now.day);
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final view = widget.view;
    final locked = view.doc.isLocked == 1;
    final places = <String>{
      for (final v in controller.visibleViews)
        if ((v.doc.physicalLocation ?? '').trim().isNotEmpty)
          v.doc.physicalLocation!.trim(),
    }.take(8).toList();

    return SectionCard(
      title: 'Бумажный оригинал и хранение',
      subtitle: 'Учёт физического носителя, срока обязательного хранения и защиты Legal Hold',
      icon: Icons.inventory_2_outlined,
      trailing: locked
          ? Chip(
              avatar: const Icon(Icons.lock_rounded, size: 15),
              label: const Text('Legal Hold'),
              backgroundColor: theme.colorScheme.errorContainer,
              visualDensity: VisualDensity.compact,
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 300,
                child: DropdownButtonFormField<String>(
                  initialValue: _status,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Наличие оригинала',
                    prefixIcon: Icon(Icons.assignment_ind_outlined, size: 18),
                  ),
                  items: [
                    for (final e in physicalStatusLabels.entries)
                      DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => _status = v ?? 'unknown'),
                ),
              ),
              SizedBox(
                width: 300,
                child: TextField(
                  controller: _location,
                  decoration: const InputDecoration(
                    labelText: 'Место хранения бумаги',
                    hintText: 'Сейф, полка 2, синяя папка',
                    prefixIcon: Icon(Icons.place_outlined, size: 18),
                  ),
                ),
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _inventory,
                  decoration: InputDecoration(
                    labelText: 'Инвентарный код / стикер',
                    hintText: 'DOC-0042',
                    prefixIcon: const Icon(Icons.qr_code_2_rounded, size: 18),
                    suffixIcon: Platform.isAndroid
                        ? IconButton(
                            tooltip: 'Сканировать штрихкод камерой',
                            onPressed: _scanInventoryCode,
                            icon: const Icon(Icons.qr_code_scanner_rounded),
                          )
                        : null,
                  ),
                ),
              ),
            ],
          ),
          if (places.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in places)
                  ActionChip(
                    label: Text(
                      p,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _location.text = p),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Срок хранения:', style: theme.textTheme.labelMedium),
              ChoiceChip(
                label: const Text('3 года'),
                selected:
                    _retention != null &&
                    _retention!.year == DateTime.now().year + 3,
                onSelected: (_) => _presetRetention(3),
              ),
              ChoiceChip(
                label: const Text('5 лет'),
                selected:
                    _retention != null &&
                    _retention!.year == DateTime.now().year + 5,
                onSelected: (_) => _presetRetention(5),
              ),
              ChoiceChip(
                label: const Text('10 лет'),
                selected:
                    _retention != null &&
                    _retention!.year == DateTime.now().year + 10,
                onSelected: (_) => _presetRetention(10),
              ),
              ChoiceChip(
                label: const Text('Бессрочно'),
                selected: _retention == null,
                onSelected: (_) => _presetRetention(null),
              ),
              OutlinedButton.icon(
                onPressed: _pickRetention,
                icon: const Icon(Icons.event_outlined, size: 16),
                label: Text(
                  _retention == null
                      ? 'Дата хранения'
                      : 'До ${formatDate(_retention)}',
                ),
              ),
              if (view.isRetentionDue)
                Chip(
                  label: const Text('К утилизации / пересмотру'),
                  backgroundColor: theme.colorScheme.errorContainer,
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: locked
                  ? theme.colorScheme.errorContainer.withValues(alpha: 0.45)
                  : theme.colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.45,
                    ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                  size: 18,
                  color: locked
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Legal Hold («Несгораемый»): блокирует удаление и операции с вложениями. Снятие — по мастер-паролю.',
                  ),
                ),
                Switch(
                  value: locked,
                  onChanged: controller.busy
                      ? null
                      : (v) => _toggleLegalHold(v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _saving || controller.busy ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined, size: 18),
              label: const Text('Сохранить место хранения'),
            ),
          ),
        ],
      ),
    );
  }
}
