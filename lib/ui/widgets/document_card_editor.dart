import 'dart:convert';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../core/calendar/traffic_light_evaluator.dart';
import '../../core/templates/template_defaults.dart';
import '../../core/utils/dr_date.dart';
import '../../data/models.dart';
import 'common.dart';
import 'new_document_dialog.dart';
import 'tag_chip.dart';

/// Full editable card of a document. Keeps the traffic-light deadline logic
/// visible while editing (workday calendar preview) and preserves custom
/// fields (ИНН, ОГРН, VIN, СТС, паспорт).
class DocumentCardEditor extends StatefulWidget {
  const DocumentCardEditor({super.key, required this.view, this.onSaved});

  final DocumentView view;
  final VoidCallback? onSaved;

  @override
  State<DocumentCardEditor> createState() => _DocumentCardEditorState();
}

class _DocumentCardEditorState extends State<DocumentCardEditor> {
  final _title = TextEditingController();
  final _docNumber = TextEditingController();
  final _externalNumber = TextEditingController();
  final _issuer = TextEditingController();
  final _owner = TextEditingController();
  final _category = TextEditingController();
  final _location = TextEditingController();
  final _cost = TextEditingController();
  final _notes = TextEditingController();
  final _tags = TextEditingController();
  final _custodyHolder = TextEditingController();
  final _inn = TextEditingController();
  final _ogrn = TextEditingController();
  final _vin = TextEditingController();
  final _plate = TextEditingController();
  final _passport = TextEditingController();
  final _snils = TextEditingController();
  final _kpp = TextEditingController();
  final _bik = TextEditingController();
  final _bankAccount = TextEditingController();
  final _birthDate = TextEditingController();
  final _counterparty = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _vehicleModel = TextEditingController();
  final _policyNumber = TextEditingController();
  final _caseNumber = TextEditingController();
  final _cadastral = TextEditingController();
  final _signatory = TextEditingController();
  final _recurrence = TextEditingController();
  final _buffers = TextEditingController();
  final _workdays = TextEditingController();
  final _leadTime = TextEditingController();

  late String _docType;
  late String _currency;
  String? _workspaceId;
  late String _deadlineMode;
  late String _custodyStatus;
  late bool _isPerpetual;
  DateTime? _issueDate;
  DateTime? _dueDate;
  DateTime? _custodyGivenAt;
  DateTime? _custodyReturnDue;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(widget.view);
  }

  @override
  void didUpdateWidget(covariant DocumentCardEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.view.id != widget.view.id) {
      _load(widget.view);
    }
  }

  void _load(DocumentView v) {
    final d = v.doc;
    _title.text = d.title;
    _docNumber.text = d.docNumber ?? '';
    _externalNumber.text = d.externalNumber ?? '';
    _issuer.text = d.issuer ?? '';
    _owner.text = d.ownerName ?? '';
    _category.text = d.category ?? '';
    _location.text = d.physicalLocation ?? '';
    _cost.text = d.estimatedCost == null
        ? ''
        : (d.estimatedCost! == d.estimatedCost!.roundToDouble()
              ? d.estimatedCost!.round().toString()
              : d.estimatedCost!.toStringAsFixed(2));
    _notes.text = d.notes ?? '';
    _tags.text = v.tags.map((t) => t.name).join(', ');
    _custodyHolder.text = d.custodyHolder ?? '';
    _docType = d.docType;
    _currency =
        const {'RUB', 'USD', 'EUR', 'KZT', 'CNY', 'BYN'}.contains(d.currency)
        ? d.currency
        : 'RUB';
    _workspaceId = d.workspaceId;
    _deadlineMode = d.deadlineMode == 'workdays' ? 'workdays' : 'calendar';
    _custodyStatus = d.custodyStatus;
    _isPerpetual = d.isPerpetual == 1;
    _issueDate = msToDate(d.issueDate);
    _dueDate = msToDate(d.dueDate);
    _custodyGivenAt = msToDate(d.custodyGivenAt);
    _custodyReturnDue = msToDate(d.custodyReturnDue);
    _recurrence.text = d.recurrenceRule ?? '';
    _buffers.text = v.bufferDays.join(', ');
    _workdays.text = d.workdaysCount?.toString() ?? '';
    _leadTime.text = d.leadTimeDays > 0 ? d.leadTimeDays.toString() : '';
    Map<String, dynamic> cf = {};
    try {
      final m = jsonDecode(d.customFieldsJson);
      if (m is Map) cf = m.cast<String, dynamic>();
    } catch (_) {}
    String s(String k) => cf[k]?.toString() ?? '';
    _inn.text = s('inn');
    _ogrn.text = s('ogrn');
    _vin.text = s('vin');
    _plate.text = s('vehicle_plate');
    _passport.text = s('passport');
    _snils.text = s('snils');
    _kpp.text = s('kpp');
    _bik.text = s('bik');
    _bankAccount.text = s('bank_account');
    _birthDate.text = s('birth_date');
    _counterparty.text = s('counterparty');
    _address.text = s('address');
    _phone.text = s('phone');
    _email.text = s('email');
    _vehicleModel.text = s('vehicle_model');
    _policyNumber.text = s('policy_number');
    _caseNumber.text = s('case_number');
    _cadastral.text = s('cadastral_number');
    _signatory.text = s('signatory');
    _error = null;
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _docNumber,
      _externalNumber,
      _issuer,
      _owner,
      _category,
      _location,
      _cost,
      _notes,
      _tags,
      _custodyHolder,
      _inn,
      _ogrn,
      _vin,
      _plate,
      _passport,
      _snils,
      _kpp,
      _bik,
      _bankAccount,
      _birthDate,
      _counterparty,
      _address,
      _phone,
      _email,
      _vehicleModel,
      _policyNumber,
      _caseNumber,
      _cadastral,
      _signatory,
      _recurrence,
      _buffers,
      _workdays,
      _leadTime,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  List<int> _parseBuffers() {
    final list =
        _buffers.text
            .split(RegExp(r'[,\s;]+'))
            .map((e) => int.tryParse(e.trim()))
            .whereType<int>()
            .where((e) => e > 0)
            .toList()
          ..sort((a, b) => b.compareTo(a));
    return list.isEmpty ? VaultRepositoryDefaults.buffers : list;
  }

  void _applyTemplate(CardTemplate tpl, AppController controller) {
    setState(() {
      _docType = tpl.docType;
      if (tpl.category.isNotEmpty) _category.text = tpl.category;
      _recurrence.text = tpl.recurrenceRule ?? '';
      if (tpl.estimatedCost != null)
        _cost.text = tpl.estimatedCost!.round().toString();
      _buffers.text = tpl.defaultBufferDays.join(', ');
      if (tpl.defaultLeadTimeDays > 0)
        _leadTime.text = tpl.defaultLeadTimeDays.toString();
      if (_title.text.trim().isEmpty) _title.text = tpl.titleHint;
    });
    showSnack(
      context,
      'Шаблон «${tpl.name}» применён — проверьте поля и сохраните.',
    );
  }

  Future<void> _save() async {
    final controller = AppScope.read(context);
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Название документа не может быть пустым.');
      return;
    }
    if (_deadlineMode == 'workdays' &&
        !_isPerpetual &&
        (_issueDate != null) &&
        (_workdays.text.trim().isNotEmpty) &&
        int.tryParse(_workdays.text.trim()) == null) {
      setState(() => _error = 'Количество рабочих дней должно быть числом.');
      return;
    }
    if (_custodyStatus == 'handed_out' && _custodyHolder.text.trim().isEmpty) {
      setState(
        () =>
            _error = 'Укажите, кому выдан оригинал (поле «У кого находится»).',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final number = _docNumber.text.trim();
      if (number.isNotEmpty) {
        final dups = await controller.repo.findLogicalDuplicates(
          docNumber: number,
          issueDate: _issueDate,
          excludeId: widget.view.id,
        );
        if (dups.isNotEmpty && mounted) {
          final other = dups.first;
          final proceed = await confirmAction(
            context,
            title: 'Возможный дубликат',
            message:
                'Уже есть документ с номером «$number»${_issueDate != null ? ' и той же датой выдачи' : ''}: «${other.title}»${dups.length > 1 ? ' и ещё ${dups.length - 1}' : ''}. Всё равно сохранить карточку?',
            confirmLabel: 'Всё равно сохранить',
          );
          if (!proceed) {
            if (mounted) setState(() => _saving = false);
            return;
          }
        }
      }
      final existing =
          (await controller.repo.loadView(widget.view.id))?.doc ??
          widget.view.doc;
      Map<String, dynamic> cf = {};
      try {
        final m = jsonDecode(existing.customFieldsJson);
        if (m is Map) cf = m.cast<String, dynamic>();
      } catch (_) {}
      void put(String k, String v) {
        final t = v.trim();
        if (t.isEmpty) {
          cf.remove(k);
        } else {
          cf[k] = t;
        }
      }

      put('inn', _inn.text);
      put('ogrn', _ogrn.text);
      put('vin', _vin.text);
      put('vehicle_plate', _plate.text);
      put('passport', _passport.text);
      put('snils', _snils.text);
      put('kpp', _kpp.text);
      put('bik', _bik.text);
      put('bank_account', _bankAccount.text);
      put('birth_date', _birthDate.text);
      put('counterparty', _counterparty.text);
      put('address', _address.text);
      put('phone', _phone.text);
      put('email', _email.text);
      put('vehicle_model', _vehicleModel.text);
      put('policy_number', _policyNumber.text);
      put('case_number', _caseNumber.text);
      put('cadastral_number', _cadastral.text);
      put('signatory', _signatory.text);

      final workdays = int.tryParse(_workdays.text.trim());
      final derivedDue =
          _deadlineMode == 'workdays' &&
              !_isPerpetual &&
              _issueDate != null &&
              workdays != null &&
              workdays > 0
          ? controller.repo.computeDueDate(
              _issueDate,
              mode: 'workdays',
              workdaysCount: workdays,
            )
          : null;
      final draft = DocumentDraft(
        workspaceId: _workspaceId,
        docType: _docType,
        title: _title.text.trim(),
        docNumber: _docNumber.text.trim(),
        externalNumber: _externalNumber.text.trim(),
        issuer: _issuer.text.trim(),
        ownerName: _owner.text.trim(),
        category: _category.text.trim(),
        issueDate: _issueDate,
        dueDate: derivedDue ?? _dueDate,
        leadTimeDays: int.tryParse(_leadTime.text.trim()) ?? 0,
        isPerpetual: _isPerpetual,
        deadlineMode: _deadlineMode,
        workdaysCount: workdays,
        bufferDays: _parseBuffers(),
        statusOverride: existing.statusOverride,
        recurrenceRule: _recurrence.text.trim().isEmpty
            ? null
            : _recurrence.text.trim(),
        estimatedCost: double.tryParse(
          _cost.text.replaceAll(',', '.').replaceAll(' ', ''),
        ),
        currency: _currency,
        physicalLocation: _location.text.trim(),
        custodyStatus: _custodyStatus,
        custodyHolder: _custodyHolder.text.trim(),
        custodyGivenAt: _custodyGivenAt,
        custodyReturnDue: _custodyReturnDue,
        customFields: cf,
        notes: _notes.text.trim(),
        tags: _tags.text
            .split(RegExp(r'[,;]'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
      );
      await controller.repo.updateDocument(widget.view.id, draft);
      await controller.refresh();
      if (mounted) {
        showSnack(context, 'Карточка сохранена.');
        widget.onSaved?.call();
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Не удалось сохранить: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final theme = Theme.of(context);
    final repo = controller.repo;
    final workdays = int.tryParse(_workdays.text.trim());
    DateTime? computedDue;
    if (_deadlineMode == 'workdays' &&
        _issueDate != null &&
        workdays != null &&
        workdays > 0) {
      computedDue = repo.computeDueDate(
        _issueDate,
        mode: 'workdays',
        workdaysCount: workdays,
      );
    }
    // Requisites (ИНН, сумма, адрес, контрагент, паспорт, VIN...) are useful
    // on any card type, including contracts/recurring rules produced by OCR
    // and AutoRouter actions.
    const showCustom = true;
    final weekendWarning = _deadlineMode == 'calendar'
        ? controller.calendar.weekendWarning(_dueDate)
        : null;
    final leadDays = int.tryParse(_leadTime.text.trim()) ?? 0;
    final submitBy = _dueDate != null && leadDays > 0 && !_isPerpetual
        ? _dueDate!.subtract(Duration(days: leadDays))
        : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final twoCols = w >= 700;
        final half = twoCols ? (w - 12) / 2 : w;
        Widget cell(Widget child) => SizedBox(width: half, child: child);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionCard(
              title: 'Основные сведения',
              subtitle:
                  'Поля, отмеченные OCR, можно проверить и поправить здесь',
              icon: Icons.badge_outlined,
              trailing: controller.templates.isEmpty
                  ? null
                  : PopupMenuButton<CardTemplate>(
                      tooltip: 'Заполнить из шаблона',
                      onSelected: (t) => _applyTemplate(t, controller),
                      itemBuilder: (ctx) => [
                        for (final t in controller.templates)
                          PopupMenuItem(
                            value: t,
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.auto_awesome_outlined,
                                size: 18,
                              ),
                              title: Text(t.name),
                              subtitle: Text(
                                '${docTypeTitle(t.docType)} · ${t.category}',
                                style: theme.textTheme.labelSmall,
                              ),
                            ),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome_outlined,
                              size: 17,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Шаблон',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: _title,
                      decoration: const InputDecoration(
                        labelText: 'Название документа *',
                        prefixIcon: Icon(Icons.title_rounded, size: 18),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  cell(
                    DropdownButtonFormField<String>(
                      initialValue: docTypeOptions.containsKey(_docType)
                          ? _docType
                          : 'standard',
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Тип документа',
                        prefixIcon: Icon(Icons.category_outlined, size: 18),
                      ),
                      items: [
                        for (final e in docTypeOptions.entries)
                          DropdownMenuItem(
                            value: e.key,
                            child: Text(
                              e.value,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) =>
                          setState(() => _docType = v ?? 'standard'),
                    ),
                  ),
                  cell(
                    DropdownButtonFormField<String?>(
                      initialValue:
                          controller.workspaces.any(
                            (ws) => ws.id == _workspaceId,
                          )
                          ? _workspaceId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Рабочее пространство',
                        prefixIcon: Icon(Icons.folder_outlined, size: 18),
                      ),
                      items: [
                        for (final ws in controller.workspaces)
                          DropdownMenuItem<String?>(
                            value: ws.id,
                            child: Text(
                              ws.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _workspaceId = v),
                    ),
                  ),
                  cell(
                    _field('№ документа', _docNumber, Icons.numbers_rounded),
                  ),
                  cell(
                    _field(
                      'Внешний № / исх. №',
                      _externalNumber,
                      Icons.alternate_email_rounded,
                    ),
                  ),
                  cell(
                    _field(
                      'Орган / контрагент',
                      _issuer,
                      Icons.account_balance_outlined,
                    ),
                  ),
                  cell(
                    _field(
                      'Владелец / ответственный',
                      _owner,
                      Icons.person_outline_rounded,
                    ),
                  ),
                  cell(
                    _field('Категория', _category, Icons.label_outline_rounded),
                  ),
                  cell(
                    _field(
                      'Место хранения оригинала',
                      _location,
                      Icons.inventory_outlined,
                    ),
                  ),
                  cell(
                    _field(
                      'Оценочная стоимость',
                      _cost,
                      Icons.payments_outlined,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                  cell(
                    DropdownButtonFormField<String>(
                      initialValue: _currency,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Валюта',
                        prefixIcon: Icon(
                          Icons.currency_exchange_rounded,
                          size: 18,
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'RUB', child: Text('RUB — ₽')),
                        DropdownMenuItem(value: 'USD', child: Text(r'USD — $')),
                        DropdownMenuItem(value: 'EUR', child: Text('EUR — €')),
                        DropdownMenuItem(value: 'KZT', child: Text('KZT — ₸')),
                        DropdownMenuItem(value: 'CNY', child: Text('CNY — ¥')),
                        DropdownMenuItem(value: 'BYN', child: Text('BYN — Br')),
                      ],
                      onChanged: (v) => setState(() => _currency = v ?? 'RUB'),
                    ),
                  ),
                  cell(
                    _field(
                      'Теги (через запятую)',
                      _tags,
                      Icons.sell_outlined,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  SizedBox(width: w, child: _tagsPreview(controller)),
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: _notes,
                      maxLines: 3,
                      minLines: 1,
                      decoration: const InputDecoration(
                        labelText: 'Примечание',
                        prefixIcon: Icon(Icons.notes_rounded, size: 18),
                        alignLabelWithHint: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SectionCard(
              title: 'Сроки и светофор',
              subtitle: 'Срок по рабочим дням считается по производственному календарю РФ (2025–2028)',
              icon: Icons.traffic_rounded,
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  cell(
                    _DateEdit(
                      label: 'Дата выдачи / получения',
                      value: _issueDate,
                      onChanged: (d) => setState(() => _issueDate = d),
                    ),
                  ),
                  cell(
                    _DateEdit(
                      label: 'Срок исполнения (до)',
                      value: _dueDate,
                      onChanged: (d) => setState(() => _dueDate = d),
                    ),
                  ),
                  SizedBox(
                    width: half,
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'calendar',
                          label: Text('Календарные дни'),
                          icon: Icon(Icons.calendar_month_rounded, size: 16),
                        ),
                        ButtonSegment(
                          value: 'workdays',
                          label: Text('Рабочие дни РФ'),
                          icon: Icon(Icons.work_outline_rounded, size: 16),
                        ),
                      ],
                      selected: {_deadlineMode},
                      onSelectionChanged: (s) =>
                          setState(() => _deadlineMode = s.first),
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                  if (_deadlineMode == 'workdays')
                    SizedBox(
                      width: half,
                      child: TextField(
                        controller: _workdays,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Рабочих дней с даты выдачи',
                          prefixIcon: Icon(Icons.timelapse_rounded, size: 18),
                        ),
                      ),
                    ),
                  cell(
                    TextField(
                      controller: _leadTime,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Запас времени до срока, дней',
                        prefixIcon: Icon(
                          Icons.hourglass_empty_rounded,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: half,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Бессрочный документ',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        Switch(
                          value: _isPerpetual,
                          onChanged: (v) => setState(() => _isPerpetual = v),
                        ),
                      ],
                    ),
                  ),
                  cell(
                    _field(
                      'Пороги светофора, дней (через запятую)',
                      _buffers,
                      Icons.tune_rounded,
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: _recurrence,
                      decoration: const InputDecoration(
                        labelText: 'Периодичность (RRULE, напр. FREQ=YEARLY;INTERVAL=1 или FREQ=MONTHLY)',
                        prefixIcon: Icon(Icons.autorenew_rounded, size: 18),
                      ),
                    ),
                  ),
                  if (submitBy != null)
                    Container(
                      width: w,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: DocRadarColors.trafficWarning.withValues(
                          alpha: 0.1,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: DocRadarColors.trafficWarning.withValues(
                            alpha: 0.35,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.outbox_outlined,
                            size: 18,
                            color: DocRadarColors.trafficWarning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Подать не позднее: ${formatDateLongRu(submitBy)} (запас времени $leadDays ${pluralRu(leadDays, 'день', 'дня', 'дней')} до срока).',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: statusForegroundColor(
                                  context,
                                  TrafficStatus.warning,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (weekendWarning != null)
                    Container(
                      width: w,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: DocRadarColors.trafficWarning.withValues(
                          alpha: 0.08,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.weekend_outlined,
                            size: 18,
                            color: DocRadarColors.trafficWarning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              weekendWarning,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (computedDue != null)
                    Container(
                      width: w,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.08,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.event_available_rounded,
                            size: 18,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Расчётный срок: ${formatDateLongRu(computedDue)} (${workdays} раб. дн. с ${formatDate(_issueDate)}). Сохраните карточку, чтобы применить.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (_dueDate == null || _dueDate != computedDue)
                            TextButton(
                              onPressed: () =>
                                  setState(() => _dueDate = computedDue),
                              child: const Text('Подставить'),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (showCustom) ...[
              const SizedBox(height: 16),
              SectionCard(
                title: 'Реквизиты',
                subtitle: 'ИНН, ОГРН, СНИЛС, КПП, банковские реквизиты, VIN, СТС, паспорт — извлекаются OCR и участвуют в поиске',
                icon: Icons.fingerprint_rounded,
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    cell(
                      _field(
                        'ИНН',
                        _inn,
                        Icons.tag_rounded,
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    cell(
                      _field(
                        'ОГРН / ОГРНИП',
                        _ogrn,
                        Icons.tag_rounded,
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    cell(
                      _field(
                        'СНИЛС',
                        _snils,
                        Icons.badge_outlined,
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    cell(_field('КПП', _kpp, Icons.apartment_outlined)),
                    cell(
                      _field(
                        'БИК банка',
                        _bik,
                        Icons.account_balance_outlined,
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    cell(
                      _field(
                        'Расчётный счёт',
                        _bankAccount,
                        Icons.numbers_rounded,
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    cell(
                      _field('Дата рождения', _birthDate, Icons.cake_outlined),
                    ),
                    cell(
                      _field(
                        'VIN автомобиля',
                        _vin,
                        Icons.directions_car_outlined,
                      ),
                    ),
                    cell(_field('Госномер (СТС)', _plate, Icons.pin_rounded)),
                    cell(
                      _field(
                        'Серия и номер паспорта',
                        _passport,
                        Icons.contact_page_outlined,
                      ),
                    ),
                    cell(
                      _field(
                        'Контрагент',
                        _counterparty,
                        Icons.business_rounded,
                      ),
                    ),
                    cell(_field('Адрес', _address, Icons.location_on_outlined)),
                    cell(
                      _field(
                        'Телефон',
                        _phone,
                        Icons.phone_outlined,
                        keyboardType: TextInputType.phone,
                      ),
                    ),
                    cell(
                      _field(
                        'E-mail',
                        _email,
                        Icons.alternate_email_rounded,
                        keyboardType: TextInputType.emailAddress,
                      ),
                    ),
                    cell(
                      _field(
                        'Марка / модель ТС',
                        _vehicleModel,
                        Icons.directions_car_filled_outlined,
                      ),
                    ),
                    cell(_field('Полис', _policyNumber, Icons.shield_outlined)),
                    cell(
                      _field(
                        'Номер дела / производства',
                        _caseNumber,
                        Icons.gavel_rounded,
                      ),
                    ),
                    cell(
                      _field(
                        'Кадастровый номер',
                        _cadastral,
                        Icons.home_work_outlined,
                      ),
                    ),
                    cell(_field('Подписант', _signatory, Icons.draw_outlined)),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            SectionCard(
              title: 'Хранение оригинала',
              subtitle: 'Где находится бумажный документ и кому передан',
              icon: Icons.inventory_2_outlined,
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  cell(
                    DropdownButtonFormField<String>(
                      initialValue: _custodyStatus,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Статус оригинала',
                        prefixIcon: Icon(Icons.flag_outlined, size: 18),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'in_storage',
                          child: Text('На месте (в архиве)'),
                        ),
                        DropdownMenuItem(
                          value: 'handed_out',
                          child: Text('Выдан под контроль возврата'),
                        ),
                        DropdownMenuItem(
                          value: 'on_hand',
                          child: Text('На руках'),
                        ),
                        DropdownMenuItem(
                          value: 'submitted',
                          child: Text('Передан в орган'),
                        ),
                        DropdownMenuItem(
                          value: 'returned',
                          child: Text('Возвращён'),
                        ),
                      ],
                      onChanged: (v) =>
                          setState(() => _custodyStatus = v ?? 'in_storage'),
                    ),
                  ),
                  cell(
                    _field(
                      'У кого находится (кому передан)',
                      _custodyHolder,
                      Icons.person_search_outlined,
                    ),
                  ),
                  cell(
                    _DateEdit(
                      label: 'Когда передан',
                      value: _custodyGivenAt,
                      onChanged: (d) => setState(() => _custodyGivenAt = d),
                    ),
                  ),
                  cell(
                    _DateEdit(
                      label: 'Ожидаемая дата возврата',
                      value: _custodyReturnDue,
                      onChanged: (d) => setState(() => _custodyReturnDue = d),
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer.withValues(
                    alpha: 0.6,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: theme.colorScheme.onErrorContainer,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Создан ${formatDateTime(DateTime.fromMillisecondsSinceEpoch(widget.view.doc.createdAt))} · изменён ${formatDateTime(DateTime.fromMillisecondsSinceEpoch(widget.view.doc.updatedAt))}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_rounded, size: 18),
                  label: Text(_saving ? 'Сохранение…' : 'Сохранить карточку'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _tagsPreview(AppController controller) {
    final entered = _tags.text
        .split(RegExp(r'[,;]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final existing = controller.manageableTags;
    final colorByName = <String, String?>{
      for (final t in existing) t.name.trim().toLowerCase(): t.colorHex,
    };
    final enteredLower = entered.map((e) => e.toLowerCase()).toSet();
    final suggestions = existing
        .where((t) => !enteredLower.contains(t.name.trim().toLowerCase()))
        .toList();
    if (entered.isEmpty && suggestions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final name in entered)
            TagChip(
              name: name,
              colorHex: colorByName[name.toLowerCase()],
              compact: true,
            ),
          if (entered.isNotEmpty && suggestions.isNotEmpty)
            const SizedBox(width: 4),
          for (final t in suggestions)
            ActionChip(
              label: Text(t.name),
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final current = _tags.text.trim();
                final sep = current.isEmpty ? '' : ', ';
                final next = '$current$sep${t.name}';
                _tags.value = TextEditingValue(
                  text: next,
                  selection: TextSelection.collapsed(offset: next.length),
                );
                setState(() {});
              },
            ),
        ],
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController c,
    IconData icon, {
    TextInputType? keyboardType,
    ValueChanged<String>? onChanged,
  }) => TextField(
    controller: c,
    keyboardType: keyboardType,
    onChanged: onChanged,
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, size: 18),
    ),
  );
}

class VaultRepositoryDefaults {
  static const buffers = [60, 30, 7, 1];
}

class _DateEdit extends StatelessWidget {
  const _DateEdit({
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
              : IconButton(
                  tooltip: 'Очистить дату',
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: () => onChanged(null),
                ),
        ),
        child: Text(
          value == null ? 'Не задано' : formatDate(value),
          style: TextStyle(
            color: value == null ? theme.colorScheme.onSurfaceVariant : null,
          ),
        ),
      ),
    );
  }
}
