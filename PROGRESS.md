# DocRadar — Progress & Verification Log

Local-first encrypted document vault (Dart 3 / Flutter, Windows + Android).
No cloud backends, telemetry, remote OCR/LLM or REST APIs are used anywhere in
the app.

## Status by stage (spec v3.0)

| Stage | Scope                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             | Status                         |
| ----- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------ |
| 0     | Project setup, dependencies, assets (Roboto fonts, calendars, templates, tray icon), SQLCipher native-asset hook                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  | Done                           |
| 1     | Core pure-Dart: date helpers, RU production calendar 2025–2028, recurrence, traffic-light evaluator (7 states), Argon2id + AES-256-GCM 64 KiB chunked blobs, recovery key, VaultManager, SQLCipher Drift schema (15 tables + FTS5, versioned migrations), BlobStore                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | Done                           |
| 2     | Data layer: VaultRepository (documents, attachments, OCR, workspaces, dossiers, tags, action items, audit, trash), models, deduplication                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | Done                           |
| 3     | Services: settings, secure keystore, PDF rendering (pdfrx/pdfium), OCR (text layer via pdfrx; images via Tesseract on Android/iOS or external `tesseract` on desktop), field parser, import/export (CSV, built-in XLSX reader/writer, PDF reports, ICS), notifications, desktop tray/hotkey/panic lock, sharing intent                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            | Done                           |
| 4     | UI (Russian, adaptive desktop/mobile): onboarding + recovery key, lock screen (password, recovery reset, `.drbackup` restore), dashboard, registry + import wizard, inbox, document card + files/OCR/redaction/preview, dossiers, reports, sync, trash, settings                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  | Done                           |
| 5     | Sync & backup: LAN HTTPS+WSS server/client with self-signed ECDSA P-256 certificate and strict SHA-256 certificate pinning, HMAC-SHA256 request signing, X25519+HKDF+AES-256-GCM QR pairing (JSON payload with `cert_sha256`, 120 s TTL), encrypted sync folder (`.drsync`) and `.drbak` exchange, HLC + merge engine with conflicts, live WebSocket updates, `.drbackup` containers with manifest v2 + checksums/rotation, WebDAV, local backups                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Done                           |
| 6     | Verification: `build_runner`, `flutter analyze`, `flutter test`; documentation & repository setup                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Done (with build limits below) |
| 7     | Feature completion pass per TZ v3.0: registry modes «Документы»/«Пункты предписаний» with configurable columns, facets, grouping, saved views, bulk actions, Split View; Control Matrix pivot; audit screen; document card extras (copy requisites, reminders, custody, correspondence closure, recurring completion, proof files, sharing); bundle ZIP AES-256 with `Опись_пакета.xlsx`; PDF thumbnails; report/PDF printing; dashboard `fl_chart` horizon; `Ctrl+K` command palette; undo toasts; watch folder; `Ctrl+V`/drag-drop import; QR labels; `.drsync` import/export; download policies + on-demand attachment fetch; 1 MB chunked resumable sync; WebDAV delta sync (shared store abstraction with the local sync folder); mDNS discovery `_docradar._tcp` with manual `IP:port` fallback; auto-lock, `FLAG_SECURE`, Android home widget, deep links `docradar://`, alert quiet hours, backups rotation, Vault Health, private workspaces, per-field HLCs, schema v2 migrations/indexes                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | Done                           |
| 8     | Completion & new-features pass (22.12.2026): multi-page offline document scanner (camera/gallery/files → Ч/Б filter in isolate → A4 PDF → Inbox/card); deadline calculator (calendar/workdays, backwards lead time, weekend warning); custom card templates constructor (saved_presets, synced); duplicate finder (SHA-256 file duplicates + logical number/date card duplicates, cleanup actions); monthly interactive deadline calendar on dashboard; built-in Help & hotkeys screen with OCR diagnostics/queue; append-only document comments; audit journal XLSX/CSV export; batch QR-label PDF for registry selection; backup SHA-256 verification UI; sequential pending-OCR runner with cancel; Windows.Media.Ocr (WinRT via PowerShell, rus+eng) with Tesseract fallback; Android deep-link bridge (`docradar://` warm/cold intents) and corrected UTF-8 widget/layout with nearest deadlines + «+ Скан»; Android Tesseract plugin psm/rus+eng tuning; GitHub Actions CI + one-click Windows/Android build workflows (APK universal/split + AAB + Windows zip, optional release signing via secrets, tag releases)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        | Done                           |
| 9     | Offline auto-update & auto-build (22.12.2026): `UpdateService` checks a local folder (`<appDir>/updates` or user-selected/synced folder) for `docradar_update.json` + package, validates platform/version/build/size/SHA-256 in isolate, rejects path traversal; Windows detached PowerShell updater waits for exit, safely extracts ZIP over the app folder and restarts exe; Android copies verified APK to cache/FileProvider and opens the system installer (`ru.docradar/updater`, `REQUEST_INSTALL_PACKAGES`); automatic check on unlock + every 6 h + manual check, optional auto-install (off by default), Settings section & dashboard update banner, command palette action; local production-calendar update (`calendar_update.json` auto-merge + Settings JSON import); `build-all.yml` now runs automatically on pushes to main, assembles `DocRadar-update-package` with `docradar_update.json` (SHA-256 manifest from pubspec version) and updates rolling prerelease `auto-latest` (tags publish full releases), uploads artifacts for all builds                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Done                           |
| 10    | Top-tier polish & reliability pass (22.12.2026): Appearance Studio — 4 accent palettes (Бирюза/Индиго/Изумруд/Янтарь), 3 densities, high contrast, unified WCAG-AA traffic palette and contrast tests; pinned documents on dashboard synced via `saved_presets` without schema migration; desktop shortcuts (`Ctrl+K/N/L/Shift+L`, `Ctrl+,`, `F1`), search button in rail, Matrix in mobile menu; pending-OCR banner on dashboard and OCR suggestions preserving custom fields/workdays; mobile responsive registry card + working preview bottom sheet + onboarding form first + responsive dialogs/settings; locked private workspaces completely hidden in registry, trash, audit, duplicates, control matrix, dossiers, link picker and bundle export; sync merge now applies attachment OCR/role/delete updates (LWW, local `local_state` kept) and operation `delete` tombstones, `purgeDocument` emits tag/link/dossier tombstones, dossier requirement changelog fixed; notification calendar passed + snooze IDs preserved across applyPlan; reports/sync error feedback, lock-screen scratch cleanup, auto-lock skips during busy import/OCR, delete deadline text uses trash policy, unified traffic colours                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           | Done                           |
| 11    | Top-tier tags, reminders & privacy pass (22.12.2026): tag manager `/tags` (dashboard quick action, command palette, mobile menu) with rename, merge, colour palette (`colorHex`, WCAG-AA `TagChip`), delete, usage counts, privacy filtering for locked workspaces, deterministic tag UUIDv5 across devices and tombstone-aware renames; fixed tag filter by id/name/id-prefix compatibility and coloured clickable tag chips in registry, preview and document header; reminder snooze persisted in synced encrypted `saved_presets` (1h/3h/tomorrow 9:00/3d/7d/custom date, resume, auto re-schedule timer, excluded from notification plan/counts); private notification mode hides titles/doc numbers; debounced notification/tray refresh after mutations and signature-based re-planning; fixed missing trash load (`loadAllViews(includeDeleted:true)`), mobile `/doc/:id` bottom-nav navigation, `Flexible`-in-`Wrap` header bug and orphan blob cleanup for tombstoned attachments (shared blobs preserved, sync folder skips deleted attachments); `_fieldLevelTables` fixed for `dossier_requirements`; dossier pin toggle revived; contrast fixes in inbox/dossiers/editor                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            | Done                           |
| 12    | OCR & document scanner overhaul (22.12.2026): non-destructive scanner (stored EXIF-normalized originals, adaptive B/W with integral-image local threshold, gray/color/original filters, deskew ±8°, white-margin autocrop, manual crop dialog, rotate left/right, page reorder/delete + undo, fullscreen zoom preview, small-grid previews, per-page processing progress with cancellation, PopScope leave confirmation, editable PDF title, Inbox/registry destination, duplicate-safe save, `vault/tmp` cleanup, Windows clipboard paste, no camera button on desktop, image-only picker filtering, safe picked-file cleanup policy preserving user files); OCR pipeline (applied `OcrOptions` from settings: languages/PSM/preprocess/autocrop/deskew/retry/max PDF pages/DPI, isolate preprocessing, adaptive retry pass, Tesseract TSV weighted confidence, WinRT language mapping + fallback, plain text extraction, per-page raster progress/cancel, PDF text-layer merge without overwriting good text, old OCR text preserved when rerun gives no text, manual OCR text editing + copy, suggestions re-parsed on open and viewer state kept across refresh, honest queue summary with failed/low-quality/empty/unavailable counters and cancel, per-attachment OCR progress, serialized OCR jobs, disabled auto-OCR on import option, settings persistence via JSON); parser/quality (INN/OGRN/SNILS checksums, KPP/BIK/bank account/birth date, explicit due-date labels, slash/hyphen dates, fixed multi-branch date group parsing, Cyrillic-safe regexes/word forms/templates, Cyrillic lexical scoring, 0..100 confidence normalization); card requisites & search (SNILS/KPP/BIK/account/birth date fields, custom requisite search); tests (26 unit + 4 widget tests incl. 8.6 MP integral overflow, WinRT timeout cleanup, PDF text layer + raster page limit, OCR on attach-to-document, 320/390 px overflow, non-destructive color restore, crop/undo, settings persistence)                                                                                    | Done                           |
| 13    | Archive & AutoRouter module (23.12.2026): schema v3 additive migration (`archive_folders`, `smart_folders`, `routing_rules`, `folder_classifier_terms`, `routing_batches`; `documents` folder/archive/physical/retention/Legal-Hold/route fields; `attachments` WebP thumb nonce/cache/offload fields; `paired_devices` role/VPN/mirror fields) with HLC changelog specs for all new tables/fields; ArchiveRepository (cycle-safe folder tree CRUD/reparenting, move/archive/unarchive, smart folders, auto-archive closed docs, Legal Hold guards on delete and attachment mutations); RoutingRepository + offline `assets/presets/routing_presets.json` (ПБ, ТБ, ГО и ЧС, Договоры, Личное) and AutoRouterEngine (priority rules with dynamic `{year}/{month}/{issuer}/{owner}` path creation, keyword taxonomy, local TF-IDF learning/feedback, confidence thresholds 0.8/0.5, batch Dry-Run/apply/undo); BulkImportService (recursive isolated import, structure mirroring, pause/cancel, dedup by SHA-256 pre-encryption, OCR/route hook), DeduplicationService audit, 50-file/5-duplicate test; SmartFolderQuery presets & filters; FTS5 `snippet()` search across OCR/inventory/physical location, Bundle Tray export, thumbnails (encrypted WebP ≤30 KB) and responsive Archive UI (desktop tree + table/grid/timeline + Split preview; mobile folders/search/cache badges/PC badge, routing rules screen, Dry Run dialog, physical location/Legal Hold card, routing suggestion bar); On-Demand Vault: EndpointResolver cascade LAN 800 ms→VPN→Mirror→Offline, Page Preview API `GET /api/v1/blobs/{uuid}/page/{n}` with pinned-HMAC auth & <250 KB WebP, BlobCacheManager priority-0 download/checksum, LRU eviction never deleting pinned/Legal-Hold/unsynced files, Auto-Offload after `synced_to_primary=1`, folder offline pin, OnDemandPdfViewer; IncrementalBackupService `.drbak` v2 (DB snapshot + new blobs only, SHA-256 restore chain verification); deep links `/archive`; tests: 15 archive unit + 8 on-demand/backup + 5 archive widget tests (total 253) | Done                           |
| 14    | Archive completeness & reliability pass (23.12.2026): on-demand client now signs every PC request with paired-device HMAC (GET page preview, Range-resumable original download with retry/backoff, priority-0 direct path and checksum/decrypt in BlobCacheManager); SyncClient/SyncServer mark blobs `synced_to_primary=1` after upload ack so Auto-Offload/LRU work end-to-end (LRU/offload maintenance gated to Android so PC originals are never evicted); folder offline pin covers nested subfolders; SyncScreen device card edits `device_role`, personal VPN host/port and fallback-mirror flag, endpoint cascade filters by role/mirror permission, refresh after changes; BulkImportService scans directories in isolate (`scanDirectoryAsync`), controller honors per-import `queueOcr`/`autoSort`, archived imports set statusOverride; Archive UI workspace selector, folder icon/color/description editor, folder offline pin, direct «Документ в архив» creation with folder/archived/workspace fields in NewDocumentDialog, smart-folder constructor with tags/type/physical/retention/pins/date filters and OCR-aware smart-folder text matching, live first-page preview in Split View, global Bundle Tray bar in shell; AutoRouter rules editor supports multi-condition AND/OR, min_confidence, target folder picker and auto-archive action, configurable thresholds/auto-archive days/cache limit/offload days in Settings, Undo-last-batch in Archive & Rules screens, AutoRouter clears accepted/stale suggestions; incremental `.drbak` v2 create/restore-chain UI in Settings with staged chain copy outside the vault, incomplete-chain/SHA-256 rejection, password probe before swap, preserved device.json/PINs/logs/TLS/backups, pre-restore rollback and sidecar latest-state continuation; WebP thumbnails (<=30 KB) generated on attachment import with JPEG fallback; tests: controller signed-HTTP on-demand download + page preview, new-document-in-archive widget, async scan, latestState, 255 tests total                                 | Done                           |
| 15    | Final completeness pass (23.12.2026): schema v4 data-only migration enables fallback mirror for existing `paired_devices` with `device_role='primary_vault'` (v3→v4 migration test on file DB); `PcStatusMonitor` wired into AppController on Android with safe try/catch/disposed guards and periodic 20s endpoint refresh; priority-0 on-demand page/original requests pause background `SyncClient` push/pull/upload/download and `SyncFolderTransport` folder/WebDAV loops via cooperative `isPaused` gate, verified by SyncClient/SyncFolderTransport pause tests; Auto-pin option for Android (`AppSettings.archiveAutoPinHot`) keeps urgent traffic statuses and open prescriptions in offline cache during LRU/Auto-Offload; bulk import now finishes immediately and runs OCR + auto-routing in a tracked background queue (vault-session cancellation, single auto-route per document, polite wait for user OCR, errors contained, not blocking the dialog); rule `min_confidence` is now a real auto-apply threshold (below global threshold rule becomes suggestion-only) with UI chips; drag&drop folder on Windows/desktop opens BulkImportDialog seeded with folder path (preview/structure/OCR/AutoRouter) instead of ignoring directories; tests: schema v4 migration (v3→v4 + v1/v2→v4 rebuilds), PcStatusMonitor transitions/resilience/degrade, rule threshold suggestion even with raised medium threshold, hot-doc LRU protection, background bulk OCR/auto-route with tracked session, dropped-folder bulk-import dialog, priority-0 sync pause for SyncClient/SyncFolderTransport, settings round-trip, controller on-demand/restore; total 268 tests                                                                                                                                                                                                                                                                                                                                                                                                     | Done                           |

## Verification results

- `dart run build_runner build --delete-conflicting-outputs` — succeeds
  (`lib/core/database/app_database.g.dart` is committed).
- `flutter analyze` — **0 errors, 0 warnings, 237 info** (`flutter analyze --no-fatal-infos` exits 0; info-level lints are non-fatal and mostly come from the pinned Flutter/pdfrx packages plus `curly_braces_in_flow_control_structures` after the new formatter style). On 23.12.2026 after the final completeness pass the check reports **0 errors, 0 warnings**.
- `flutter test --concurrency=2` — **268 tests passed, 0 failed** on Windows; on
  Linux CI the PDFium thumbnail rendering test is skipped on headless Ubuntu because
  pdfrx 2.4.8 cannot load pdfium there (the app targets Windows and Android and the
  test runs on Windows locally). On this machine the default parallel file
  concurrency can exhaust thread limits with isolate-heavy tests, so CI and local
  runs use `--concurrency=2`.
  - `test/unit/ocr_scanner_upgrade_test.dart` — adaptive B/W with shadows,
    autocrop, deskew, prepareForOcr upscale/grayscale/BW, ScanCrop transforms;
    scanner invalid-input rejection, non-destructive filter switch restoring
    color from stored original, preview ≤420 px, clockwise rotation, normalized
    crop, picked-source deletion policy, supported formats; INN/OGRN/SNILS/VIN/
    KPP/BIK/account validators, multi-requisite parsing, slash/hyphen dates,
    explicit due labels, relative deadline anchors, Cyrillic templates; quality
    confidence 0..100 and Russian lexical words; OcrOptions/AppSettings
    round-trip/normalization; TSV confidence parsing, engine args, WinRT
    language tags, plain-text extraction, cancellation; fake WinRT retry pass
    and temp cleanup; controller queue summary, manual OCR text edit, custom
    fields/search, auto-OCR-on-import toggle, preserving existing OCR text on
    empty rerun, OCR on add-attachment to existing card, temp-file isolation in
    `vault/tmp`, 8.6 MP adaptive-B/W integral overflow guard, WinRT bridge
    timeout output cleanup, PDF text-layer extraction and raster page limit
    reporting.
  - `test/scanner_widget_test.dart` — scanner layout on 320×640 and 390×844
    without overflow, filter switch re-rendering color from original, delete +
    undo, crop dialog apply, OCR settings section on 390 px persisting language/
    PSM/preprocess/scanner filter without overflow.
  - `test/unit/crypto_vault_test.dart` — Argon2id/AES-GCM, chunked 11 MiB blob,
    AAD binding, SQLCipher opening & no-plaintext check, vault create/unlock/
    recovery-key reset/panic lock/backup container round-trip.
  - `test/unit/workday_traffic_light_test.dart` — RU calendar, workday math,
    7-state traffic-light priority, badges, deadlines.
  - `test/unit/sync_core_test.dart` — HLC monotonicity & skew tolerance,
    HMAC request signing/verification, freshness window, X25519 pairing +
    AES-256-GCM payload exchange, sync DTO JSON.
  - `test/unit/ocr_and_templates_test.dart` — offline OCR field parser (dates,
    relative workday/calendar deadlines, INN/OGRN, VIN/plate, invalid dates),
    deduplicator, OCR quality heuristics, bundled templates.
  - `test/unit/reports_import_test.dart` — XLSX writer/reader round-trip (incl.
    Excel serial dates), CSV BOM/semicolon/quotes, auto-mapping, preview
    validation, ICS (RFC 5545 CRLF + VALARM).
  - `test/unit/repository_features_test.dart` — repository features: workspaces,
    dossiers, action items, audit, purge/tombstones, duplicates, legacy presets,
    per-field HLC changes, FTS search, Control Matrix data.
  - `test/unit/sync_services_test.dart` — QR pairing payloads (JSON + legacy),
    TLS identity generation/pinning, HTTPS/WSS server↔client E2E (pairing,
    wrong-pin rejection, two-way changelog, 1 MB chunked upload, resumable
    Range download, revoke), sync folder transport (deltas, blobs, download
    policies), WebDAV sync store (delta + blob exchange over a fake WebDAV
    client), `.drsync` export/import, mDNS `_docradar._tcp` broadcast/discovery
    (fake Bonsoir platform) and graceful fallback when the plugin is absent.
  - `test/unit/controller_test.dart` — AppController flows (init, unlock, deep
    links, OCR cancel, private workspaces, download policies, live sync,
    join vault from pairing).
  - `test/unit/services_misc_test.dart` — notification quiet hours + plan,
    ClipboardGuard, WatchFolderService, VaultHealthService, BackupService
    DRBK create/unpack/checksum tamper/restore/rotation, PDF thumbnail
    generation, matrix XLSX workbook.
  - `test/unit/new_features_test.dart` — deadline calculator (calendar/workdays,
    backwards, weekend warning), monthly deadline calendar grid/worst status,
    document scanner Ч/Б filter/rotation/PDF in isolate, batch QR-label PDF,
    notification plan home-widget lines contain no document titles, audit
    XLSX/CSV export, backup SHA-256 verification, Windows.Media.Ocr bridge
    script/output normalization + OCR assets/engine description, duplicate file
    and card groups, append-only comments, controller custom templates
    persistence and pending-OCR queue.
  - `test/unit/update_service_test.dart` — app version matches pubspec,
    semantic version/build comparison, manifest parsing/traversal rejection,
    update folder checks (available/up-to-date/missing/size/hash/invalid),
    re-verification before install, Android APK staging & installer statuses,
    Windows updater injection/safe ZIP validation, controller auto-check on
    unlock + install (vault locks), local calendar update import/merge, settings
    persistence of auto-update preferences.
  - `test/unit/archive_module_test.dart` — schema v4 tables/columns/FTS, v3→v4 data migration enabling fallback mirror for existing primary PCs on a file DB plus v1/v2→v4 rebuild migrations (dropped archive tables/columns/indexes), folder cycle protection/reparenting, Legal Hold guards, auto-archive closed docs, HLC merge of archive/smart/rule/term/batch entities, FTS5 snippet highlights (OCR, inventory code, physical location), WebP thumbnail ≤30 KB, recursive 50-file bulk import (5 duplicates, folder mirroring, cancel token), duplicate audit/empty cards, smart-folder filters, preset accuracy ≥90% on 20 texts, dynamic path templates/actions/batch undo, high/medium thresholds and learning confidence growth after manual transfers, rule `min_confidence` below the global threshold becoming suggestion-only (even when the global medium threshold is raised).
  - `test/unit/archive_on_demand_test.dart` — EndpointResolver LAN→VPN failover <1 s/mirror/offline/timeout, `PcStatusMonitor` periodic LAN/VPN/offline transitions and label, BlobCacheManager remote page preview + priority-0 original checksum checks, LRU protecting pinned/Legal-Hold/unsynced/hot-doc blobs and Auto-Offload, large PDF page preview WebP <250 KB, authenticated SyncServer `/blobs/{uuid}/page/{n}` HTTP endpoint (signed PUT marks synced_to_primary), AppController signed on-demand original + page preview integration over real HTTPS, background bulk import (OCR + auto-route after return), `.drbak` v2 incremental chain creation only with new blobs, latestState continuation and SHA-256 restore/mismatch rejection.
  - `test/unit/archive_resilience_test.dart` — `PcStatusMonitor` throwing resolver never leaks unhandled async errors from `checkNow`/`start`, recovers to VPN after resolver heals, and degrades online→offline on a later resolver failure; `dispose()` suppresses `onChanged` and keeps the current endpoint; `archiveAutoPinHot` settings JSON round-trip.
  - `test/unit/sync_pause_test.dart` — cooperative `isPaused` gate holds `SyncFolderTransport` and `SyncClient` push/pull/blob loops while a priority-0 on-demand transfer is active and resumes to completion after release.
  - `test/archive_widget_test.dart` — desktop Archive table/grid/timeline switching, FTS snippet highlighting, narrow mobile folder/search/cache badges, archived docs excluded from dashboard counters, PhysicalLocationCard metadata save, RoutingRulesScreen list/toggle, bulk-import dialog seeded with a dropped folder path, direct creation of an archived document in a chosen folder through NewDocumentDialog.
  - Current app version: **1.4.2+7** (`pubspec.yaml` and
    `lib/core/app_version.dart`; enforced by the unit test).
  - `test/widget_test.dart` — full UI cycle: onboarding → create vault →
    recovery key confirmation → dashboard → registry → settings → theme
    switch → Appearance Studio accent/density → `F1` help → lock. The mobile
    flow lives in `test/mobile_smoke_test.dart` (390×844: form-first
    onboarding, private workspace privacy in registry/audit, preview bottom
    sheet, mobile menu Matrix, settings without overflow).
  - `test/unit/appearance_test.dart` — appearance settings round-trip, accent/
    density fallback, WCAG AA contrast for all accents and status pills,
    high-contrast tokens, missing-deadline badge text, help shortcut list.
  - `test/unit/pinned_docs_test.dart` — pinned document presets, duplicate and
    new version preserve custom fields/custody data, `purgeDocument` emits
    tag/link/dossier tombstones and clears dossier links.
  - `test/unit/controller_improvements_test.dart` — pinned views ordering,
    OCR suggestions apply custom fields/workdays changes, notification plan
    receives production calendar, trash views refresh/restore, pending OCR and
    visible attachments exclude locked private workspaces.
  - `test/unit/sync_merge_engine_test.dart` — attachment OCR/role/delete merge
    (LWW, `local_state` preserved, tombstone by `operation: delete`, stale HLC,
    conflict JSON safety, audit append-only, tombstone PK fallback, malformed
    minimal payload/corrupt base64 resilience, no resurrection after purge).
  - `test/unit/tags_snooze_test.dart` — tag rename/merge/colour/delete/changelog,
    tag filter by id and name, deterministic tag UUIDv5, tombstone-name rename
    resurrection, reminder snooze presets/plan/expiry, private notifications,
    controller tag privacy, notification debounce refresh, shared-blob cleanup.
  - `test/mobile_smoke_test.dart` also verifies the mobile trash screen
    (visible/restorable, hidden private absent), tag manager rename/colour,
    coloured tag chip + reminder snooze dialog in document card, and settings
    without overflow.
  - `test/lock_widget_test.dart` — lock screen rejects wrong password, accepts
    correct one, re-locks.

## Build limitations (honest notes)

- **Windows desktop build (`flutter build windows`)**: not produced on the
  local build machine (Visual Studio C++ workload / MSVC is absent), but
  **GitHub Actions run 50968634077 (commit `cb957d6`, release 1.2.0) successfully
  built `flutter build windows --release`** on `windows-latest` (VS 2026 /
  MSVC 14.52) and published `DocRadar-windows-x64-release.zip` (27,386,056 bytes,
  SHA-256 `59a58d1166c4967b1e2821999eda41bb0f344eedff94442aa93c19128ccf8137`);
  the same pipeline was previously verified in run 50941677963. Required fix:
  `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS` in
  `windows/CMakeLists.txt` because MSVC 14.52 rejects C++/WinRT's
  `<experimental/coroutine>` used by `local_auth_windows` (STL1011).
- **Android APK**: not compiled on the local machine (JDK 21 installed at
  `D:\tools\jdk-21`, Android SDK 36 present; local build not run this pass), but
  **GitHub Actions run 50968634077 (commit `cb957d6`, release 1.2.0) successfully
  built** the debug APK (267,764,036 bytes), universal release APK (159,480,990
  bytes, SHA-256 `6bc24f85f1010c5abb4dfadcecf23796d3b4be38bf310d60fbdb383d57040767`),
  split-per-ABI release APKs (arm64-v8a / armeabi-v7a / x86_64) and `.aab`
  (124,607,279 bytes) on `ubuntu-latest` with Temurin JDK 21. The same pipeline
  was previously verified in run 50941677963. Required fixes: app
  `compileSdk = 37` + `coreLibraryDesugaring` (`desugar_jdk_libs:2.1.4`) for
  `flutter_local_notifications 23` / `receive_sharing_intent` /
  `androidx.core`; root Groovy `android/build.gradle` forces `compileSdk 37`
  on every plugin module after evaluation (old plugins declare 33/34) and
  disables release `lintVital` (AGP 9.3.1 lint crashes on plugin sources under
  JDK 17); CI uses JDK 21. Release signing is automatic when repository secrets
  `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
  `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` are set (see
  `android/app/build.gradle.kts`); otherwise release builds fall back to debug
  signing so the artifacts remain installable.
- **CI**: GitHub Actions run 50968634086 (commit `cb957d6`) passed on Linux:
  `flutter analyze --no-fatal-infos` reported 0 errors/0 warnings (201 info) and
  tests finished **194 passed, 1 skipped** (PDFium thumbnail on headless Ubuntu).
- **Auto-update release verified**: run 50968634077 built
  `DocRadar-update-package` with `docradar_update.json` (version `1.2.0`,
  build `3`, manifest released_at `2026-12-22T04:18:04Z`, SHA-256 for the
  Windows zip and universal APK above) and created/updated the rolling
  prerelease
  [`auto-latest`](https://github.com/thodstein/docradar/releases/tag/auto-latest)
  containing all 8 assets (Windows zip, Android debug/universal/split APKs,
  `.aab` and `docradar_update.json`).
- **Manual workflow dispatch release verified**: `build-all.yml` publish step
  previously required `github.event_name == 'push'`, so **Run workflow** on
  `main` finished green without updating the release. Fixed in `0d3db64` to
  `if: github.ref == 'refs/heads/main'`; manual run
  [50975570495](https://github.com/thodstein/docradar/actions/runs/50975570495)
  (commit `0d3db64`) passed and updated `auto-latest`:
  body/notes commit `0d3db64`, manifest `released_at 2026-12-22T05:05:52Z`
  (version `1.2.0`, build `3`, Windows zip 27,386,048 bytes SHA-256
  `df707f617484f45613d16de43d9db2ff4e929ac00ad6d8a017e35bff28c4d2d9`,
  universal APK 159,480,990 bytes SHA-256
  `4f8c4f222e2b5ecf8f79e6d90971af0560d95929929d1a54f6eae23fc73e1123`);
  all 8 assets show `updatedAt 2026-12-22T05:06Z` (GitHub keeps the release's
  original `publishedAt` when assets are replaced).
- **Per-build prereleases verified**: run
  [50979196020](https://github.com/thodstein/docradar/actions/runs/50979196020)
  (commit `a9c68f9`) created
  [`auto-build-1.2.0-b3-20261222-053214-a9c68f9`](https://github.com/thodstein/docradar/releases/tag/auto-build-1.2.0-b3-20261222-053214-a9c68f9)
  as a fresh prerelease (`createdAt 2026-12-22T05:32:43Z`, 8 assets with
  `updatedAt 05:32Z`, body with version/build/commit/run) and updated the
  rolling `auto-latest` alias (body points to the new build, assets
  `updatedAt 05:32:55Z`). Each `main` build now creates its own dated release;
  only the newest 5 `auto-build-*` releases are kept (`KEEP_BUILD_RELEASES`),
  old ones are pruned automatically.
- **Offline auto-update**: the app never checks the network. `UpdateService`
  reads `docradar_update.json` + package from a local folder (default
  `<appDir>/updates`, configurable in Settings → Автообновление, e.g. a
  Syncthing/cloud-synced folder or USB drive), checks version/build/size/SHA-256
  and installs: Windows via detached PowerShell `Expand-Archive` after locking
  and exiting (read-only install folders are rejected with a manual-unpack
  hint), Android via FileProvider + system installer
  (`REQUEST_INSTALL_PACKAGES`; user grants unknown-sources permission when
  prompted). Automatic installation is opt-in because the manifest is not
  cryptographically signed (SHA-256 proves integrity, not authorship). The
  app builds successfully on GitHub Actions (Windows + Android, see above);
  the Windows self-updater script and Android FileProvider/installer flow have
  not yet been exercised on a real installed release / device (only unit tests
  with fake installers and ZIP validation), so verify the first real update on
  a test installation.
  The production calendar can also be updated offline by importing a JSON file
  (merged into `<appDir>/calendar_update.json` and auto-loaded on start).
- **Auto-build on GitHub Actions**: pushing to `main` now builds Windows and
  Android automatically, creates the `DocRadar-update-package` artifact with
  `docradar_update.json`, and updates/creates the rolling prerelease
  `auto-latest` with all packages; tags `v*` publish a normal release. Bump the
  version in `pubspec.yaml` and `lib/core/app_version.dart` (enforced by a unit
  test) so installed apps detect the new build as newer.
- **OCR engines**: PDFs with a text layer are extracted by pdfrx on every
  platform; scanned PDF pages are rasterized with uniform aspect-preserving
  scaling and processed page-by-page with progress/cancel (limit and DPI from
  settings, skipped pages reported). Images are preprocessed in isolates
  (EXIF orientation, cap/upscale, optional deskew/autocrop, contrast or
  adaptive B/W) before recognition; low-quality passes are optionally retried
  with an alternate preprocessing/PSM. Scans/images use: **Windows** —
  built-in offline `Windows.Media.Ocr` (WinRT, language mapped from settings:
  `ru-RU`/`en-US`, user-language fallback; verified live on this machine with
  Russian text) and fallback to a local `tesseract` executable (PATH /
  `DOCRADAR_TESSERACT`) with bundled `rus`+`eng` traineddata; **Android/iOS** —
  bundled `flutter_tesseract_ocr` with `assets/tessdata/rus.traineddata` +
  `eng.traineddata` (args `preserve_interword_spaces=1`, PSM from settings);
  **Linux** — local Tesseract. Desktop Tesseract uses TSV output to compute
  length-weighted mean confidence for quality scoring. The Windows bridge sends
  its PowerShell script via `-EncodedCommand` and writes OCR text to a UTF-8
  sibling file inside `vault/tmp` (avoiding codepage mangling of Cyrillic) that
  is deleted in `finally`; all prepared/scaled OCR rasters also live only in
  `vault/tmp` and are removed in `finally` and on lock/Panic Lock. Plain text
  attachments (TXT/MD/CSV/LOG) are read directly offline. When no engine is
  reachable the UI reports OCR as unavailable instead of failing silently.
  Rerunning OCR never wipes existing OCR text when the new pass returns no
  text; operator can edit/copy OCR text manually, and queue results report
  recognized / low-quality / empty / failed / unavailable / remaining counts.
  OCR and scanner preferences persist in `settings.json` (no schema migration).
- **Dependency pinning**: `pdfrx: 2.4.8` (exact), `image: 4.10.2` (exact),
  `archive: ^4.0.9` (locked 4.0.9) are required because newer versions pull
  native-asset hooks that need a C compiler on the Windows host or an archive
  API incompatible with `archive 4.0.9` (capped by `pdf`). Do not blindly
  upgrade these without a compiler toolchain. `pointycastle` is pinned at
  `^4.0.0` and `basic_utils` at `^5.8.2` for self-signed ECDSA P-256 TLS
  certificates.
- **TLS identity**: each vault generates a self-signed ECDSA P-256 certificate
  (`<vault>/lan_tls/cert.pem` + PKCS#8 `key.pem`) on first server start; the
  SHA-256 fingerprint of the DER certificate is placed in the pairing QR and
  pinned by clients (`paired_devices.cert_fingerprint_sha256`). The certificate
  is not included in `.drbackup`/`.drbak` payloads: legacy `.drbackup` restore
  regenerates the identity (existing paired devices must re-pair with a fresh
  QR), while `.drbak` v2 chain restore preserves the previous vault's
  `lan_tls`, `device.json`, PINs, logs and `backups`. Legacy pairing links
  without `cert_sha256` fall back to trust-on-first-use
  (the X25519 QR secret still protects key exchange). `basic_utils 5.8.2`
  writes a malformed `keyUsage` bit string that BoringSSL rejects, so
  `extKeyUsage: serverAuth` is emitted without `keyUsage` (valid X.509).
- **Android additions verified in CI, not on a live device**: `MainActivity.kt`
  (FLAG_SECURE, deep links, share-intent), `DocRadarWidgetProvider.kt` + widget
  layout are compiled by the GitHub Actions Android build (APK/AAB), but not on
  this local machine and not exercised on a live device; mDNS discovery
  (`bonsoir`) and WorkManager background sync were verified against fake Dart
  platform interfaces/unit tests only, not on a live network. Manual `IP:port`
  and QR pairing remain the fallback if mDNS is unavailable. WebDAV delta sync
  is exercised against an in-memory WebDAV client fake, not against a real
  WebDAV server; real Android LAN/VPN on-demand and real WebDAV remain manual
  verification items.
- **WebDAV for sync and backups**: WebDAV credentials (URL, login, password in
  secure storage) configured in «Настройки → Резервные копии» are reused for
  the encrypted delta sync folder (`webdavSyncFolder`, default
  `docradar-sync`); the server stores only encrypted `.drdelta`/`.enc` files
  and the non-sensitive `vault_manifest.json`.
- The `excel` package was replaced by a built-in OOXML XLSX reader in
  `lib/features/registry/import_wizard.dart` to keep `archive 4.0.9`
  compatibility.
- `flutter pub get` prints a Windows plugin symlink warning (Developer Mode)
  but resolves successfully.
- Widget tests that mount `DocRadarApp` and initialise a vault are split into
  separate files (`widget_test.dart`, `lock_widget_test.dart`): in a single
  `flutter test` process, `rootBundle.loadString` from a second mounted
  `DocRadarApp` in the same isolate does not complete after the first test's
  fake-async zone tears down. Separate test files run in separate isolates and
  exercise identical flows.

## Local-first / security invariants implemented

- Master password → Argon2id (configurable params, fast params in tests) →
  KEK → unwraps randomly generated DEK; Recovery Key (24-word BIP39-style) wraps
  a copy of the DEK.
- All files stored as encrypted blobs (`AES-256-GCM`, 64 KiB chunks, per-blob
  nonce, AAD-bound header); decrypted temp files live only in `vault/tmp` or
  app temp dirs and are wiped on lock, Panic Lock, startup and in `finally`.
- SQLCipher database key derived via HKDF-SHA256 from DEK; `PRAGMA
cipher_memory_security = ON`; database never stores raw file bytes.
- Panic Lock: wipes keys, closes DB/network listeners, scrubs temp dirs,
  cancels notifications (their text contains document titles) and hides window.
- WebDAV password only in platform secure storage (`docradar.webdav.password`);
  `settings.json`/`device.json` contain no secrets; logs use `SafeLog` with
  redaction and no `print()` in production code.
- Sync request auth: HMAC-SHA256 over device + timestamp + method + path +
  body hash, 5-minute freshness window; pairing via X25519 + HKDF + AES-256-GCM
  envelope; merge uses HLC timestamps and records conflicts.
