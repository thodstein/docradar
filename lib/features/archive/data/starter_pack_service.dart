import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' as d;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../app/app_controller.dart';
import '../../../core/database/app_database.dart';
import '../../../data/document_repository.dart';
import '../../../data/models.dart';
import '../../../services/font_service.dart';
import '../domain/smart_folder_query.dart';
import 'archive_repository.dart';
import 'routing_repository.dart';

/// Summary of an additive starter-pack seeding pass.
class StarterPackResult {
  const StarterPackResult({
    this.foldersCreated = 0,
    this.smartFoldersCreated = 0,
    this.rulesImported = 0,
    this.tagsCreated = 0,
    this.documentsCreated = 0,
    this.dossiersCreated = 0,
  });

  final int foldersCreated;
  final int smartFoldersCreated;
  final int rulesImported;
  final int tagsCreated;
  final int documentsCreated;
  final int dossiersCreated;

  String get summary {
    final parts = <String>[
      if (foldersCreated > 0) 'папок: $foldersCreated',
      if (smartFoldersCreated > 0) 'умных папок: $smartFoldersCreated',
      if (rulesImported > 0) 'правил: $rulesImported',
      if (tagsCreated > 0) 'тегов: $tagsCreated',
      if (documentsCreated > 0) 'документов: $documentsCreated',
      if (dossiersCreated > 0) 'досье: $dossiersCreated',
    ];
    if (parts.isEmpty) {
      return 'Готовый комплект уже добавлен — дубликаты не создавались.';
    }
    return 'Добавлено — ${parts.join(', ')}.';
  }
}

/// Idempotent, additive starter-pack builder that turns a freshly created
/// vault into a complete, ready-to-explore DocRadar workspace with zero user
/// data entry:
///  - all 5 bundled Archive taxonomy folder trees & AutoRouter rules;
///  - all 5 built-in Smart Folders persisted with deterministic IDs;
///  - high-contrast WCAG-AA tags;
///  - 8 realistic Russian starter documents covering every traffic-light state,
///    paired `.sig`/`.p7s` signatures, versioned OCR Diff, Legal Hold, Inbox
///    auto-routing sample, and retention-due archive item (all with genuine
///    encrypted PDF attachments and OCR text);
///  - 3 pinned starter Dossiers from bundled templates.
class StarterPackService {
  const StarterPackService._();

  static const List<({String id, String name, String icon, SmartFolderQuery query})>
  _deterministicSmartFolders = [
    (
      id: 'smart_preset_receipts',
      name: 'Чеки и гарантии за год',
      icon: 'receipt_long',
      query: SmartFolderQuery(
        text: 'чек',
        createdWithinDays: 365,
        includeArchived: true,
      ),
    ),
    (
      id: 'smart_preset_no_paper',
      name: 'Документы без бумажного оригинала',
      icon: 'cloud_off',
      query: SmartFolderQuery(onlyWithoutPaper: true, includeArchived: true),
    ),
    (
      id: 'smart_preset_pinned',
      name: 'Закреплённые офлайн',
      icon: 'offline_pin',
      query: SmartFolderQuery(pinnedOfflineOnly: true, includeArchived: true),
    ),
    (
      id: 'smart_preset_unconfirmed',
      name: 'Неподтверждённые автопереносы',
      icon: 'alt_route',
      query: SmartFolderQuery(routingUnconfirmed: true, includeArchived: true),
    ),
    (
      id: 'smart_preset_retention',
      name: 'К утилизации / пересмотру',
      icon: 'delete_sweep',
      query: SmartFolderQuery(retentionDueOnly: true, includeArchived: true),
    ),
  ];

  static const List<({String name, String colorHex})> _starterTags = [
    (name: 'МЧС', colorHex: '#B42318'),
    (name: 'Проверка', colorHex: '#C2410C'),
    (name: 'ТБ', colorHex: '#1D4ED8'),
    (name: 'АПС', colorHex: '#B54708'),
    (name: 'Договор', colorHex: '#0E5B63'),
    (name: 'ОСАГО', colorHex: '#2E7D4F'),
    (name: 'Срочно', colorHex: '#B42318'),
    (name: 'ЭЦП', colorHex: '#0F766E'),
    (name: 'Оригинал в сейфе', colorHex: '#5925DC'),
  ];

  /// Idempotently populates all 5 bundled Archive taxonomy presets (folders,
  /// keyword weights, rules) and persists the 5 built-in Smart Folders.
  static Future<StarterPackResult> ensureDefaultArchiveStructure({
    required ArchiveRepository archive,
    required RoutingRepository routing,
    required VaultRepository repo,
    String? workspaceId,
  }) async {
    final ws = workspaceId ?? await repo.defaultWorkspaceId();
    final presetRes = await routing.importPresets(workspaceId: ws);
    final existingSmart = await archive.smartFolders(workspaceId: ws);
    final existingIds = {for (final s in existingSmart) s.id};
    final existingNames = {for (final s in existingSmart) s.name.toLowerCase()};

    var smartCreated = 0;
    var order = existingSmart.length;
    for (final spec in _deterministicSmartFolders) {
      if (existingIds.contains(spec.id) ||
          existingNames.contains(spec.name.toLowerCase())) {
        continue;
      }
      final existingAny = await (archive.db.select(
        archive.db.smartFolders,
      )..where((t) => t.id.equals(spec.id))).getSingleOrNull();
      if (existingAny != null && existingAny.isDeleted == 1) {
        await archive.saveSmartFolder(
          id: spec.id,
          workspaceId: ws,
          name: spec.name,
          query: spec.query,
          icon: spec.icon,
          sortOrder: order++,
        );
        await (archive.db.update(archive.db.smartFolders)
              ..where((t) => t.id.equals(spec.id)))
            .write(const SmartFoldersCompanion(isDeleted: d.Value(0)));
        smartCreated++;
        continue;
      }
      if (existingAny == null) {
        await archive.saveSmartFolder(
          id: spec.id,
          workspaceId: ws,
          name: spec.name,
          query: spec.query,
          icon: spec.icon,
          sortOrder: order++,
        );
        smartCreated++;
      }
    }

    return StarterPackResult(
      foldersCreated: presetRes.foldersCreated,
      smartFoldersCreated: smartCreated,
      rulesImported: presetRes.rulesImported,
    );
  }

  /// Idempotently fills the unlocked vault with folders, rules, smart folders,
  /// tags, 8 realistic Russian starter documents (with PDFs, OCR, signatures,
  /// version history & Legal Hold) and 3 pinned dossiers.
  static Future<StarterPackResult> seedReadyWorkspace({
    required AppController controller,
  }) async {
    final repo = controller.repo;
    final archive = controller.archiveRepo;
    final routing = controller.routingRepo;
    final ws = await repo.defaultWorkspaceId();
    final today = repo.today;
    final year = '${today.year}';

    final struct = await ensureDefaultArchiveStructure(
      archive: archive,
      routing: routing,
      repo: repo,
      workspaceId: ws,
    );

    // 1. Starter tags with high-contrast colours.
    final beforeTags = {
      for (final t in await repo.allTags()) t.name.toLowerCase(),
    };
    var tagsCreated = 0;
    for (final spec in _starterTags) {
      final tag = await repo.ensureTag(spec.name);
      if (!beforeTags.contains(spec.name.toLowerCase())) tagsCreated++;
      if (tag.colorHex == null || tag.colorHex!.trim().isEmpty) {
        await repo.updateTagColor(tag.id, spec.colorHex);
      }
    }

    // 2. Load Cyrillic Roboto fonts if available for real PDF generation.
    pw.Font? regularFont;
    pw.Font? boldFont;
    try {
      final loaded = await FontService.load();
      regularFont = pw.Font.ttf(loaded.regular.buffer.asByteData());
      boldFont = pw.Font.ttf(loaded.bold.buffer.asByteData());
    } catch (_) {}

    // Helper: check if a starter doc already exists (by inventoryCode or title).
    final existingViews = await repo.loadAllViews(includeDeleted: true);
    final existingCodes = <String>{
      for (final v in existingViews)
        if (v.doc.isDeleted == 0 && (v.doc.inventoryCode ?? '').isNotEmpty)
          v.doc.inventoryCode!,
    };
    final existingTitles = <String>{
      for (final v in existingViews)
        if (v.doc.isDeleted == 0) v.title.toLowerCase(),
    };
    bool exists(String code, String title) =>
        existingCodes.contains(code) ||
        existingTitles.contains(title.toLowerCase());

    var docsCreated = 0;
    final pinnedToEnsure = <String>[];
    final createdByCode = <String, DocumentView>{};

    Future<String> folder(List<String> segments) =>
        archive.ensureFolderPath(segments, workspaceId: ws);

    Future<DocumentView?> addDoc({
      required String code,
      required DocumentDraft draft,
      required String pdfFileName,
      required String pdfHeading,
      required List<String> pdfLines,
      required String ocrText,
      ({String filename, String content})? signature,
      bool pinOnDashboard = false,
      bool legalHold = false,
    }) async {
      if (exists(code, draft.title)) {
        final match = existingViews.where(
          (v) =>
              v.doc.isDeleted == 0 &&
              (v.doc.inventoryCode == code ||
                  v.title.toLowerCase() == draft.title.toLowerCase()),
        );
        if (match.isNotEmpty) createdByCode[code] = match.first;
        return null;
      }
      final doc = await repo.createDocument(draft);
      final pdfBytes = await _buildPdf(
        title: pdfHeading,
        lines: pdfLines,
        regularFont: regularFont,
        boldFont: boldFont,
      );
      final pdfRes = await repo.addAttachmentBytes(
        doc.id,
        pdfBytes,
        filename: pdfFileName,
        mimeType: 'application/pdf',
        role: 'primary',
      );
      final pdfAtt = pdfRes.attachment;
      if (pdfAtt != null) {
        await repo.updateAttachmentOcr(
          pdfAtt.id,
          ocrText: ocrText,
          qualityScore: 95,
          status: 'done',
          pageCount: 1,
        );
        if (signature != null) {
          await repo.addAttachmentBytes(
            doc.id,
            Uint8List.fromList(utf8.encode(signature.content)),
            filename: signature.filename,
            mimeType: 'application/pkcs7-signature',
            role: 'signature',
            parentAttachmentId: pdfAtt.id,
          );
        }
      }
      if (legalHold) {
        await repo.setDocumentLegalHold(doc.id, true);
      }
      if (pinOnDashboard) {
        pinnedToEnsure.add(doc.id);
      }
      docsCreated++;
      final loaded = await repo.loadView(doc.id);
      if (loaded != null) createdByCode[code] = loaded;
      return loaded;
    }

    // DOC-0001: Overdue Prescription + 3 action items + .sig ЭЦП
    final mchsFolder = await folder([
      'Пожарная безопасность',
      'Предписания и проверки МЧС',
      year,
    ]);
    final doc1 = await addDoc(
      code: 'DOC-0001',
      draft: DocumentDraft(
        workspaceId: ws,
        docType: 'prescription',
        title: 'Предписание ГПН МЧС № 45/2026',
        docNumber: '45/2026',
        issuer: 'ГУ МЧС России',
        category: 'Пожарная безопасность',
        issueDate: today.subtract(const Duration(days: 30)),
        dueDate: today.subtract(const Duration(days: 3)),
        bufferDays: const [30, 14, 7, 2],
        estimatedCost: 45000,
        currency: 'RUB',
        folderId: mchsFolder,
        physicalStatus: 'on_hand',
        physicalLocation: 'Сейф, полка 1, красная папка «МЧС»',
        inventoryCode: 'DOC-0001',
        tags: const ['МЧС', 'Проверка', 'Срочно', 'ЭЦП'],
        notes: 'Демонстрационное предписание с просроченным сроком, пунктами и парой ЭЦП.',
      ),
      pdfFileName: 'predpisanie_45_2026.pdf',
      pdfHeading: 'ПРЕДПИСАНИЕ ГПН МЧС № 45/2026',
      pdfLines: [
        'Орган надзора: ГУ МЧС России (Государственный пожарный надзор)',
        'Инвентарный код: DOC-0001',
        'Место хранения оригинала: Сейф, полка 1, красная папка «МЧС»',
        '1. Обновить план эвакуации на 2 этаже — исполнено.',
        '2. Провести перезарядку порошковых огнетушителей ОП-5 — в работе.',
        '3. Проверить автоматическую пожарную сигнализацию (АПС) и СОУЭ — ожидает акта.',
      ],
      ocrText:
          'ГУ МЧС России. Государственный пожарный надзор (ГПН). Предписание № 45/2026 об устранении нарушений требований пожарной безопасности. Акт проверки. Объект: административное здание. Необходимо выполнить перезарядку огнетушителей, проверку АПС и СОУЭ, обновить план эвакуации.',
      signature: (
        filename: 'predpisanie_45_2026.pdf.sig',
        content: 'DOCRADAR-DEMO-DETACHED-CMS-SIGNATURE-45-2026',
      ),
      pinOnDashboard: true,
    );
    if (doc1 != null) {
      final a1 = await repo.addActionItem(
        doc1.id,
        itemNumber: '1',
        description: 'Обновить план эвакуации на 2 этаже',
        assignee: 'Ответственный за ПБ',
        dueDate: today.subtract(const Duration(days: 10)),
      );
      await repo.setActionItemStatus(a1.id, 'done');
      await repo.addActionItem(
        doc1.id,
        itemNumber: '2',
        description: 'Провести перезарядку порошковых огнетушителей ОП-5',
        assignee: 'Служба эксплуатации',
        dueDate: today.subtract(const Duration(days: 3)),
      );
      await repo.addActionItem(
        doc1.id,
        itemNumber: '3',
        description: 'Оформить акт проверки АПС и СОУЭ',
        assignee: 'Подрядчик ТО',
        dueDate: today.add(const Duration(days: 4)),
      );
    }

    // DOC-0002: Critical Standard (ОСАГО, pinned offline)
    final autoFolder = await folder(['Личное', 'Авто']);
    await addDoc(
      code: 'DOC-0002',
      draft: DocumentDraft(
        workspaceId: ws,
        docType: 'standard',
        title: 'Полис ОСАГО XXX 0412894512',
        docNumber: 'XXX 0412894512',
        issuer: 'АО «АльфаСтрахование»',
        ownerName: 'А777АА77',
        category: 'Авто',
        issueDate: today.subtract(const Duration(days: 360)),
        dueDate: today.add(const Duration(days: 5)),
        leadTimeDays: 14,
        bufferDays: const [30, 14, 7, 1],
        estimatedCost: 11800,
        currency: 'RUB',
        folderId: autoFolder,
        physicalStatus: 'on_hand',
        physicalLocation: 'Бардачок автомобиля, папка «Документы ТС»',
        inventoryCode: 'DOC-0002',
        isPinnedOffline: true,
        tags: const ['ОСАГО', 'Срочно'],
        notes: 'Критический срок продления. Закреплён офлайн для быстрого доступа в поездке.',
      ),
      pdfFileName: 'polis_osago_0412894512.pdf',
      pdfHeading: 'ПОЛИС ОСАГО XXX 0412894512',
      pdfLines: [
        'Страховщик: АО «АльфаСтрахование»',
        'Государственный регистрационный знак ТС: А777АА77',
        'Инвентарный код: DOC-0002',
        'Статус: закреплён офлайн на мобильном устройстве.',
      ],
      ocrText:
          'Страховой полис ОСАГО серия XXX № 0412894512. АО «АльфаСтрахование». Госномер ТС А777АА77. Обязательное страхование автогражданской ответственности. Необходимо продление до окончания срока действия.',
      pinOnDashboard: true,
    );

    // DOC-0003: Warning Correspondence
    final tbCorrFolder = await folder([
      'Транспортная безопасность',
      'Переписка с ведомствами',
      year,
    ]);
    await addDoc(
      code: 'DOC-0003',
      draft: DocumentDraft(
        workspaceId: ws,
        docType: 'correspondence',
        title: 'Запрос Ространснадзора по 16-ФЗ № 18-Исх/2026',
        docNumber: '18-Исх/2026',
        issuer: 'МУГАДН Ространснадзора',
        category: 'Транспортная безопасность',
        issueDate: today.subtract(const Duration(days: 5)),
        dueDate: today.add(const Duration(days: 12)),
        bufferDays: const [14, 7, 3, 1],
        folderId: tbCorrFolder,
        physicalStatus: 'on_hand',
        physicalLocation: 'Сейф, полка 2, папка «Ространснадзор»',
        inventoryCode: 'DOC-0003',
        tags: const ['ТБ', 'Проверка'],
        notes: 'Входящий запрос ведомства. Используйте генератор сопроводительного письма для ответа.',
      ),
      pdfFileName: 'zapros_rostransnadzor_18_2026.pdf',
      pdfHeading: 'ЗАПРОС МУГАДН РОСТРАНСНАДЗОРА № 18-Исх/2026',
      pdfLines: [
        'Основание: Федеральный закон № 16-ФЗ «О транспортной безопасности»',
        'Требуется предоставить актуальный паспорт ОТБ и сведения об аттестации сил ОТБ.',
        'Инвентарный код: DOC-0003',
      ],
      ocrText:
          'МУГАДН Ространснадзора. Запрос № 18-Исх/2026. Уведомление по транспортной безопасности 16-ФЗ. Просим направить ответ на обращение, копию плана обеспечения транспортной безопасности (ПОТБ) и свидетельства об аттестации сил ОТБ.',
    );

    // DOC-0004: In-Progress Recurring
    final apsFolder = await folder([
      'Пожарная безопасность',
      'АПС и системы тушения',
    ]);
    await addDoc(
      code: 'DOC-0004',
      draft: DocumentDraft(
        workspaceId: ws,
        docType: 'recurring',
        title: 'Поверка и ТО систем АПС и СОУЭ (квартал)',
        docNumber: 'ТО-АПС-2026/Q',
        issuer: 'ООО «ПожСервис»',
        category: 'Пожарная безопасность',
        issueDate: today.subtract(const Duration(days: 65)),
        dueDate: today.add(const Duration(days: 24)),
        bufferDays: const [30, 14, 7, 2],
        statusOverride: 'in_progress',
        recurrenceRule: 'FREQ=MONTHLY;INTERVAL=3',
        estimatedCost: 28500,
        currency: 'RUB',
        folderId: apsFolder,
        physicalStatus: 'on_hand',
        physicalLocation: 'Шкаф 2, синяя папка «ПБ»',
        inventoryCode: 'DOC-0004',
        tags: const ['АПС'],
        notes: 'Регулярное ежеквартальное регламентное ТО систем пожарной автоматики.',
      ),
      pdfFileName: 'reglament_to_aps_soue.pdf',
      pdfHeading: 'РЕГЛАМЕНТ ТО СИСТЕМ АПС И СОУЭ',
      pdfLines: [
        'Подрядчик: ООО «ПожСервис»',
        'Периодичность: ежеквартально (каждые 3 месяца).',
        'Инвентарный код: DOC-0004',
        'Место хранения: Шкаф 2, синяя папка «ПБ».',
      ],
      ocrText:
          'Акт обследования и регламент ТО пожарной сигнализации АПС, системы оповещения СОУЭ и автоматического пожаротушения АУПТ. ООО «ПожСервис». Очередная поверка и техническое обслуживание по графику.',
    );

    // DOC-0005: OK Contract with v1 (archived + Legal Hold) & v2 (OCR Diff!)
    final contractsFolder = await folder(['Договоры и контрагенты']);
    const contractTitleV2 = 'Договор обслуживания ИТСОТБ № Д-104/2026';
    if (!exists('DOC-0005', contractTitleV2) &&
        !exists('DOC-0005-V1', 'Договор обслуживания ИТСОТБ № Д-104/2025')) {
      final v1 = await repo.createDocument(
        DocumentDraft(
          workspaceId: ws,
          docType: 'contract',
          title: 'Договор обслуживания ИТСОТБ № Д-104/2025',
          docNumber: 'Д-104/2025',
          issuer: 'ООО «Безопасный Транспорт»',
          category: 'Договоры',
          issueDate: today.subtract(const Duration(days: 380)),
          dueDate: today.subtract(const Duration(days: 15)),
          bufferDays: const [60, 30, 7, 1],
          estimatedCost: 95000,
          currency: 'RUB',
          folderId: contractsFolder,
          physicalStatus: 'on_hand',
          physicalLocation: 'Сейф, полка 3, папка «Договоры ТБ»',
          inventoryCode: 'DOC-0005-V1',
          tags: const ['Договор', 'ТБ', 'Оригинал в сейфе'],
          notes: 'Архивная версия 2025 года под защитой Legal Hold.',
        ),
      );
      final v1Pdf = await _buildPdf(
        title: 'ДОГОВОР № Д-104/2025 (АРХИВНАЯ РЕДАКЦИЯ)',
        lines: const [
          'Исполнитель: ООО «Безопасный Транспорт»',
          'Предмет: обслуживание ИТСОТБ, интроскопов и металлодетекторов.',
          'Стоимость: 95 000 RUB в год.',
          'Срок выезда инженера: 24 часа.',
        ],
        regularFont: regularFont,
        boldFont: boldFont,
      );
      final v1AttRes = await repo.addAttachmentBytes(
        v1.id,
        v1Pdf,
        filename: 'dogovor_104_2025.pdf',
        mimeType: 'application/pdf',
      );
      if (v1AttRes.attachment != null) {
        await repo.updateAttachmentOcr(
          v1AttRes.attachment!.id,
          ocrText:
              'Договор № Д-104/2025 оказания услуг по обслуживанию ИТСОТБ и видеонаблюдения. Стоимость услуг составляет 95 000 рублей в год. Время выезда инженера — 24 часа. Гарантия на работы 6 месяцев.',
          qualityScore: 95,
          status: 'done',
          pageCount: 1,
        );
      }

      // createNewVersion archives v1 and links parentVersionId automatically.
      final v2 = await repo.createNewVersion(
        v1.id,
        newIssueDate: today.subtract(const Duration(days: 20)),
        newDueDate: today.add(const Duration(days: 85)),
      );
      await repo.updateDocument(
        v2.id,
        DocumentDraft(
          workspaceId: ws,
          docType: 'contract',
          title: contractTitleV2,
          docNumber: 'Д-104/2026',
          issuer: 'ООО «Безопасный Транспорт»',
          category: 'Договоры',
          issueDate: today.subtract(const Duration(days: 20)),
          dueDate: today.add(const Duration(days: 85)),
          leadTimeDays: 30,
          bufferDays: const [90, 60, 30, 7],
          estimatedCost: 120000,
          currency: 'RUB',
          folderId: contractsFolder,
          isArchived: false,
          physicalStatus: 'on_hand',
          physicalLocation: 'Сейф, полка 3, папка «Договоры ТБ»',
          inventoryCode: 'DOC-0005',
          tags: const ['Договор', 'ТБ', 'Оригинал в сейфе'],
          notes: 'Актуальная редакция 2026 года. Нажмите «Сравнить с прошлой версией» для OCR Diff.',
        ),
      );
      final v2Pdf = await _buildPdf(
        title: 'ДОГОВОР № Д-104/2026 (ДЕЙСТВУЮЩАЯ РЕДАКЦИЯ)',
        lines: const [
          'Исполнитель: ООО «Безопасный Транспорт»',
          'Предмет: обслуживание ИТСОТБ, СКУД, видеонаблюдения и интроскопов.',
          'Стоимость: 120 000 RUB в год.',
          'Срок выезда инженера: 8 часов (ускоренный SLA).',
          'Гарантия на выполненные работы: 12 месяцев.',
        ],
        regularFont: regularFont,
        boldFont: boldFont,
      );
      final v2AttRes = await repo.addAttachmentBytes(
        v2.id,
        v2Pdf,
        filename: 'dogovor_104_2026.pdf',
        mimeType: 'application/pdf',
      );
      if (v2AttRes.attachment != null) {
        await repo.updateAttachmentOcr(
          v2AttRes.attachment!.id,
          ocrText:
              'Договор № Д-104/2026 оказания услуг по обслуживанию ИТСОТБ, СКУД и видеонаблюдения. Стоимость услуг составляет 120 000 рублей в год. Время выезда инженера — 8 часов (SLA). Гарантия на работы 12 месяцев.',
          qualityScore: 96,
          status: 'done',
          pageCount: 1,
        );
      }
      // Lock archived v1 with Legal Hold after creating v2.
      await repo.setDocumentLegalHold(v1.id, true);
      docsCreated += 2;
      final reloadedV2 = await repo.loadView(v2.id);
      if (reloadedV2 != null) createdByCode['DOC-0005'] = reloadedV2;
    }

    // DOC-0006: Archived Perpetual + .p7s ЭЦП (digital_only)
    final realEstateFolder = await folder(['Личное', 'Недвижимость и ЖКХ']);
    await addDoc(
      code: 'DOC-0006',
      draft: DocumentDraft(
        workspaceId: ws,
        docType: 'standard',
        title: 'Выписка из ЕГРН — помещение офиса',
        docNumber: 'КУВИ-001/2026-48120',
        issuer: 'Росреестр',
        category: 'Недвижимость',
        issueDate: today.subtract(const Duration(days: 40)),
        isPerpetual: true,
        isArchived: true,
        archivedAt: today.subtract(const Duration(days: 40)),
        folderId: realEstateFolder,
        physicalStatus: 'digital_only',
        inventoryCode: 'DOC-0006',
        tags: const ['ЭЦП'],
        notes: 'Электронная выписка Росреестра с откреплённой подписью .p7s.',
      ),
      pdfFileName: 'vypiska_egrn_office.pdf',
      pdfHeading: 'ВЫПИСКА ИЗ ЕГРН',
      pdfLines: const [
        'Орган выдачи: Федеральная служба государственной регистрации (Росреестр)',
        'Номер запроса: КУВИ-001/2026-48120',
        'Форма хранения: только электронный документ с ЭЦП (.p7s).',
      ],
      ocrText:
          'Выписка из ЕГРН об основных характеристиках и зарегистрированных правах на объект недвижимости. Росреестр. Нежилое помещение офиса. Квалифицированная электронная подпись.',
      signature: (
        filename: 'vypiska_egrn_office.pdf.p7s',
        content: 'DOCRADAR-DEMO-DETACHED-P7S-SIGNATURE-EGRN',
      ),
    );

    // DOC-0007: Inbox Unsorted (ready for AutoRouter Dry Run)
    await addDoc(
      code: 'DOC-0007',
      draft: DocumentDraft(
        workspaceId: ws,
        docType: 'standard',
        title: 'Акт обследования огнетушителей № 19',
        docNumber: '19/2026',
        issuer: 'ООО «ПожИнспект»',
        issueDate: today.subtract(const Duration(days: 2)),
        dueDate: today.add(const Duration(days: 180)),
        isInbox: true,
        inventoryCode: 'DOC-0007',
        physicalStatus: 'on_hand',
        physicalLocation: 'Входящая папка на столе',
        notes: 'Лежит во «Входящих» — нажмите «Автосортировка (Dry Run)» в Архиве, чтобы увидеть работу AutoRouterEngine.',
      ),
      pdfFileName: 'akt_ognetushiteli_19.pdf',
      pdfHeading: 'АКТ ОБСЛЕДОВАНИЯ ОГНЕТУШИТЕЛЕЙ № 19',
      pdfLines: const [
        'Проведена проверка пожарных кранов и водоотдачи.',
        'Выполнена перекатка рукавов на новое ребро.',
        'Все огнетушители исправны и опломбированы.',
      ],
      ocrText:
          'Акт № 19 проверки противопожарного оборудования. Огнетушитель ОП-5, пожарный кран, перекатка рукавов, испытание лестниц и водоотдача. Заключение: годен к эксплуатации.',
    );

    // DOC-0008: Archived Retention-Due (populates 3 Smart Folders)
    final medFolder = await folder(['Личное', 'Медицина и гарантии']);
    await addDoc(
      code: 'DOC-0008',
      draft: DocumentDraft(
        workspaceId: ws,
        docType: 'standard',
        title: 'Гарантийный талон и чек — сервер архива',
        docNumber: 'ГТ-88412',
        issuer: 'ООО «ТехноМаркет»',
        category: 'Гарантии',
        issueDate: today.subtract(const Duration(days: 120)),
        isPerpetual: true,
        isArchived: true,
        archivedAt: today.subtract(const Duration(days: 120)),
        retentionUntil: today.subtract(const Duration(days: 10)),
        folderId: medFolder,
        physicalStatus: 'digital_only',
        inventoryCode: 'DOC-0008',
        notes: 'Срок обязательного хранения истёк — виден в умной папке «К утилизации / пересмотру».',
      ),
      pdfFileName: 'warranty_check_server.pdf',
      pdfHeading: 'ГАРАНТИЙНЫЙ ТАЛОН И ЧЕК',
      pdfLines: const [
        'Товар: сервер домашнего архива DocRadar',
        'Гарантийный талон № ГТ-88412',
        'Кассовый чек приложен в электронном виде.',
      ],
      ocrText:
          'Гарантийный талон № ГТ-88412 и кассовый чек на сервер хранения данных архива. ООО «ТехноМаркет». Электронная копия без бумажного оригинала.',
    );

    // 3. Pinned starter Dossiers from bundled templates.
    final existingDossiers = await repo.allDossiers();
    final existingDossierNames = {
      for (final d in existingDossiers) d.name.toLowerCase(),
    };
    var dossiersCreated = 0;
    for (final tplId in const ['fire_safety', 'vehicle', 'contractor']) {
      final matches = VaultRepository.dossierTemplates.where(
        (t) => t.id == tplId,
      );
      if (matches.isEmpty) continue;
      final tpl = matches.first;
      if (existingDossierNames.contains(tpl.name.toLowerCase())) continue;
      final dossier = await repo.createDossier(
        name: tpl.name,
        description: tpl.description,
        workspaceId: ws,
        templateId: tpl.id,
      );
      await repo.updateDossier(dossier.id, isPinned: true);
      dossiersCreated++;
    }

    // 4. Pin key documents on the Dashboard.
    await controller.refresh(notify: false);
    for (final docId in pinnedToEnsure) {
      if (!controller.pinnedDocIds.contains(docId)) {
        await controller.togglePinnedDocument(docId);
      }
    }
    await controller.refresh();

    return StarterPackResult(
      foldersCreated: struct.foldersCreated,
      smartFoldersCreated: struct.smartFoldersCreated,
      rulesImported: struct.rulesImported,
      tagsCreated: tagsCreated,
      documentsCreated: docsCreated,
      dossiersCreated: dossiersCreated,
    );
  }

  static Future<Uint8List> _buildPdf({
    required String title,
    required List<String> lines,
    pw.Font? regularFont,
    pw.Font? boldFont,
  }) async {
    final doc = pw.Document();
    final baseStyle = regularFont != null
        ? pw.TextStyle(font: regularFont, fontSize: 12, lineSpacing: 4)
        : const pw.TextStyle(fontSize: 12, lineSpacing: 4);
    final titleStyle = boldFont != null
        ? pw.TextStyle(font: boldFont, fontSize: 16, fontWeight: pw.FontWeight.bold)
        : pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold);
    final safeTitle = regularFont != null ? title : _asciiFallback(title);
    final safeLines = regularFont != null
        ? lines
        : lines.map(_asciiFallback).toList();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('DocRadar — Демонстрационный документ', style: baseStyle),
            pw.SizedBox(height: 10),
            pw.Text(safeTitle, style: titleStyle),
            pw.Divider(),
            pw.SizedBox(height: 10),
            for (final line in safeLines) ...[
              pw.Text(line, style: baseStyle),
              pw.SizedBox(height: 6),
            ],
          ],
        ),
      ),
    );
    return doc.save();
  }

  static String _asciiFallback(String value) =>
      value.replaceAll(RegExp(r'[^\x20-\x7E]'), '?');
}
