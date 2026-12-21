# AGENTS memory

## tests

- 2026-12-21 · **tests** — В `flutter test` после первого теста, смонтировавшего `DocRadarApp` и вызвавшего `controller.init()`, второй `init()` в том же файле/процессе зависает в `rootBundle.loadString`; поэтому каждый UI-поток живёт в отдельном test-файле (`widget_test.dart`, `lock_widget_test.dart`) с общими хелперами из `test/support/widget_harness.dart`. (PROGRESS.md:72; test/support/widget_harness.dart:49)

## data-import

- 2026-12-21 · **data-import** — Round-trip собственного XLSX: `XlsxExporter` пишет даты числовыми Excel-serial (дни от 1899-12-30), `ImportWizardParser.parseXlsx` выбирает лист с наибольшим числом непустых строк (у маленького отчёта побеждает «Сводка»), а даты разбирает `parseCellDate`, а не `parseRuDate`. (lib/features/reports/xlsx_exporter.dart:299; lib/features/registry/import_wizard.dart:72,349)

## process

- 2026-12-21 · **process** — На этой машине `flutter build windows` невозможен без Visual Studio C++ workload (MSVC), а Android APK не собирался; проверки проекта — `flutter analyze` и `flutter test`, не тратить попытки на windows-сборку без установки MSVC. (PROGRESS.md:49)
- 2026-12-21 · **process** — `flutter analyze` печатает диагностики в формате `warning - ...`/`error - ...`, а не `: warning `; считать ошибки/предупреждения надо по regex `(^|\s)(error|warning) - `. На 2026-12-21 в проекте 0 ошибок/предупреждений, 48 info, `flutter test` — 127 тестов. (flutter analyze; flutter test)
- 2026-12-22 · **process** — На этой машине `flutter test` с дефолтным параллелизмом файлов зависает/падает по лимиту потоков (DartWorker) из-за isolate-тестов; запускать `flutter test --concurrency=2` (140 тестов). `flutter analyze` даёт 60 info, 0 errors/warnings; в CI используется `flutter analyze --no-fatal-infos` (exit 0). (flutter test --concurrency=2; flutter analyze --no-fatal-infos; .github/workflows/ci.yml)

## backend

- 2026-12-21 · **backend** — TLS для LAN-синхронизации: `SyncTlsStore` генерирует самоподписанный ECDSA P-256 сертификат в `<vault>/lan_tls/`; `basic_utils 5.8.2` с `keyUsage` пишет битый BIT STRING (BoringSSL: CANNOT_PARSE_LEAF_CERT), поэтому `extKeyUsage: serverAuth` ставится без `keyUsage`. `cert_sha256` в QR — SHA-256 DER сертификата; `syncWith`/`downloadSingleBlob` без пина падают с «не закреплён», несовпадение пина ловится через `isCertificateRejection` (Dart отдаёт HandshakeException внутри DioExceptionType.unknown). (lib/core/sync/sync_tls.dart; lib/services/sync/sync_client.dart)
- 2026-12-21 · **backend** — Обнаружение LAN-синхронизации: `SyncDiscoveryService` рекламирует `_docradar._tcp` через `bonsoir` при запуске `SyncServer` (TXT `vault`/`device`/`fp`, имя из `device.name`, порт `actualPort`) и ищет устройства с разрешением адресов (IPv4 в приоритете); ошибки плагина глотаются. Дельта-синхронизация абстрагирована `SyncRemoteStore`: `LocalDirSyncStore` (папка) и `WebDavSyncStore` (WebDAV, папка `settings.webdavSyncFolder`='docradar-sync', URL/логин/пароль из настроек бэкапов), общий протокол в `SyncFolderTransport.syncStore`. (lib/services/sync/sync_discovery.dart; lib/services/sync/sync_remote_store.dart; lib/services/sync/sync_folder_transport.dart)
- 2026-12-22 · **backend** — OCR на Windows: `WindowsOcrBridge` вызывает `Windows.Media.Ocr` через PowerShell (`-EncodedCommand`, картинка в env `DOCRADAR_OCR_IMAGE`), а текст пишет в UTF-8 файл `<image>.ocr.txt` в изолированной temp-папке и удаляет в `finally` (иначе консольная кодировка Windows ломает кириллицу). На этой машине WinRT OCR реально распознал русский текст; при сбое — fallback на `tesseract`. Android использует `flutter_tesseract_ocr` с `assets/tessdata/{rus,eng}.traineddata` и `psm=6`. (lib/services/winrt_ocr_bridge.dart; lib/services/ocr_service.dart; assets/tessdata_config.json)

## apk

- 2026-12-22 · **apk** — GitHub Actions: `.github/workflows/ci.yml` запускает analyze+test, `.github/workflows/build-all.yml` (workflow_dispatch или тег `v*`) собирает Windows x64 release zip и Android debug/universal/split-by-ABI APK + AAB; release-подпись через секреты `ANDROID_KEYSTORE_BASE64/PASSWORD/ALIAS/KEY_PASSWORD` и `android/key.properties`, иначе debug-подпись. Android deep links приходят через MethodChannel `ru.docradar/links` (`getInitialLink`/`onLink`), виджет показывает счётчики, 3 ближайших срока без названий и кнопку «+ Скан». (.github/workflows/build-all.yml; android/app/build.gradle.kts; android/app/src/main/kotlin/ru/docradar/docradar/MainActivity.kt; lib/core/utils/platform_links.dart)
