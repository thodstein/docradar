---
name: "GitHub Actions CI triage"
description: "Диагностика и починка GitHub Actions (CI, Windows/Android сборки, автообновление auto-latest) через gh; применять при красном CI или сломанной сборке"
---

# Диагностика CI и сборок DocRadar

1. Проверь запуски: `gh run list -L 5` (или `-w "Build Windows and Android"`, `-w CI`). Для упавшего запуска: `gh run view <id> --log-failed` или `gh api repos/thodstein/docradar/actions/jobs/<job_id>/logs > fail.log` (в PowerShell может понадобиться файл и `Select-String`).
2. Типовые причины в DocRadar:
   - **Android**: `flutter_local_notifications 23`/`receive_sharing_intent`/`androidx.core` требуют `compileSdk 37` и `coreLibraryDesugaring` (`desugar_jdk_libs:2.1.4`); старые плагины (`desktop_drop` и др.) объявляют 33/34 — `android/build.gradle` (Groovy) после `afterEvaluate` выставляет `compileSdk 37` и отключает release `lintVital`; CI использует JDK 21.
   - **Windows**: MSVC 14.52/VS 2026 падает на `local_auth_windows` (`STL1011`, `<experimental/coroutine>`) — нужен `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS` в `windows/CMakeLists.txt` до `add_subdirectory(flutter)`.
   - **Тесты**: `flutter test --concurrency=2`; PDFium-рендер-тест пропускается на headless Linux.
   - **Сборка workflow**: `build-all.yml` запускается на push в `main`, тег `v*` и вручную; job `publish` формирует `docradar_update.json` и обновляет prerelease `auto-latest`; тег публикует обычный релиз.
3. После исправления запушь коммит (если есть разрешение), дождись завершения новых запусков: `gh run watch <id> --exit-status --interval 20`, проверь артефакты: `gh release view auto-latest --json assets,url`.
4. Проверь, что версия в `pubspec.yaml` и `lib/core/app_version.dart` совпадает (тест `update_service_test.dart` это проверяет), иначе автообновление не увидит новую сборку.
5. Не оставляй временные файлы логов в репозитории; `git status` должен быть чистым после коммита.
