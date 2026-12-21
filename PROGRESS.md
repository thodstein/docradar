# DocRadar — Progress & Verification Log

Local-first encrypted document vault (Dart 3 / Flutter, Windows + Android).
No cloud backends, telemetry, remote OCR/LLM or REST APIs are used anywhere in
the app.

## Status by stage (spec v3.0)

| Stage | Scope | Status |
|-------|-------|--------|
| 0 | Project setup, dependencies, assets (Roboto fonts, calendars, templates, tray icon), SQLCipher native-asset hook | Done |
| 1 | Core pure-Dart: date helpers, RU production calendar 2025–2028, recurrence, traffic-light evaluator (7 states), Argon2id + AES-256-GCM 64 KiB chunked blobs, recovery key, VaultManager, SQLCipher Drift schema (15 tables + FTS5, versioned migrations), BlobStore | Done |
| 2 | Data layer: VaultRepository (documents, attachments, OCR, workspaces, dossiers, tags, action items, audit, trash), models, deduplication | Done |
| 3 | Services: settings, secure keystore, PDF rendering (pdfrx/pdfium), OCR (text layer via pdfrx; images via Tesseract on Android/iOS or external `tesseract` on desktop), field parser, import/export (CSV, built-in XLSX reader/writer, PDF reports, ICS), notifications, desktop tray/hotkey/panic lock, sharing intent | Done |
| 4 | UI (Russian, adaptive desktop/mobile): onboarding + recovery key, lock screen (password, recovery reset, `.drbackup` restore), dashboard, registry + import wizard, inbox, document card + files/OCR/redaction/preview, dossiers, reports, sync, trash, settings | Done |
| 5 | Sync & backup: LAN shelf server/client with HMAC-SHA256 request signing, X25519+HKDF+AES-256-GCM QR pairing, HLC + merge engine with conflicts, live WebSocket updates, `.drbackup` containers, scheduled local backups | Done |
| 6 | Verification: `build_runner`, `flutter analyze`, `flutter test`; documentation & repository setup | Done (with build limits below) |

## Verification results

- `dart run build_runner build --delete-conflicting-outputs` — succeeds
  (`lib/core/database/app_database.g.dart` is committed).
- `flutter analyze` — **0 errors, 0 warnings**; 32 `info` diagnostics, all
  deprecation notices caused by Flutter 3.50.3 / pdfrx 2.4.8 pinning and
  `package:flutter/material.dart` deprecation notices.
- `flutter test` — **62 tests passed, 0 failed**:
  - `test/unit/crypto_vault_test.dart` — Argon2id/AES-GCM, chunked 11 MiB blob,
    AAD binding, SQLCipher opening & no-plaintext check, vault create/unlock/
    recovery-key reset/panic scrub, backup container round-trip.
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
  - `test/widget_test.dart` — full UI cycle: onboarding → create vault →
    recovery key confirmation → dashboard → registry → settings → theme
    switch → lock.
  - `test/lock_widget_test.dart` — lock screen rejects wrong password, accepts
    correct one, re-locks.

## Build limitations (honest notes)

- **Windows desktop build (`flutter build windows`)**: not produced on the
  build machine because Visual Studio C++ workload (MSVC) is absent. Source
  code, Windows runner and FFI/native-asset hooks are in place; run
  `flutter build windows` on a machine with Visual Studio 2022 + "Desktop
  development with C++".
- **Android APK**: not compiled in this environment (no Gradle build attempted);
  Android SDK/JDK paths exist locally. Run `flutter build apk` on a configured
  machine.
- **OCR on Windows/Linux without Tesseract**: PDFs with a text layer are parsed
  by pdfrx on every platform; image/scan OCR requires the Tesseract binary on
  Windows/Linux (bundled `assets/tessdata_config.json` with `rus` + `eng`), or
  uses `flutter_tesseract_ocr` on Android/iOS. When no engine is present the UI
  reports OCR as unavailable (Russian message) instead of silently failing.
- **Dependency pinning**: `pdfrx: 2.4.8` (exact), `image: 4.10.2` (exact),
  `archive: ^4.0.9` (locked 4.0.9) are required because newer versions pull
  native-asset hooks that need a C compiler on the Windows host or an archive
  API incompatible with `archive 4.0.9` (capped by `pdf`). Do not blindly
  upgrade these without a compiler toolchain.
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
