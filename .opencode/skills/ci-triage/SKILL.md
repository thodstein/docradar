---
name: "GitHub Actions CI triage"
description: "Диагностика и починка GitHub Actions (CI, Windows/Android сборки, автообновление auto-latest) через gh; применять при красном CI, отсутствии новой сборки в релизах или сломанной сборке"
---

# Диагностика CI и сборок DocRadar

1. Проверь запуски: `gh run list -L 8` (или `-w "Build Windows and Android"`, `-w CI`), релизы: `gh release list -L 10` / `gh release view auto-latest --json assets,body`. Для упавшего запуска: `gh run view <id> --log-failed` или `gh api repos/thodstein/docradar/actions/jobs/<job_id>/logs > fail.log` (в PowerShell может понадобиться файл и `Select-String`).
2. Если сборка зелёная, но в релизах нет новой сборки:
   - `push` в `main` и ручной `workflow_dispatch` (**Run workflow**) должны обновлять prerelease `auto-latest`; шаг публикации в `build-all.yml` обязан иметь условие `if: github.ref == 'refs/heads/main'` (не ограничиваться `github.event_name == 'push'`). Проверь `gh release view auto-latest`: body/notes содержат SHA коммита, `docradar_update.json` — новый `released_at`, ассеты — свежие `updatedAt` (GitHub не меняет `publishedAt` при `gh release upload --clobber`). Для релиза по тегу шаг `if: startsWith(github.ref, 'refs/tags/v')` работает и при ручном запуске с выбранного тега.
   - Коммиты только с документацией можно пушить с `[skip ci]`, чтобы не запускать 15-минутные сборки.
3. Типовые причины в DocRadar:
   - **Android**: `flutter_local_notifications 23`/`receive_sharing_intent`/`androidx.core` требуют `compileSdk 37` и `coreLibraryDesugaring` (`desugar_jdk_libs:2.1.4`); старые плагины (`desktop_drop` и др.) объявляют 33/34 — `android/build.gradle` (Groovy) после `afterEvaluate` выставляет `compileSdk 37` и отключает release `lintVital`. CI использует JDK 21.
   - **Windows**: MSVC 14.52/VS 2026 падает на `local_auth_windows` (`STL1011`, `<experimental/coroutine>`) — нужен `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS` в `windows/CMakeLists.txt` до `add_subdirectory(flutter)`.
   - **Тесты**: `flutter test --concurrency=2`; PDFium-рендер-тест пропускается на headless Linux (194 passed + 1 skipped на v1.2.0); `flutter analyze --no-fatal-infos` должен давать 0 errors/warnings.
   - **Сборка workflow**: `build-all.yml` запускается на push в `main`, тег `v*` и `workflow_dispatch`; job `publish` формирует `docradar_update.json` из версии `pubspec.yaml` и обновляет prerelease `auto-latest`; тег публикует обычный релиз.
4. После исправления запушь коммит (если есть разрешение), дождись завершения новых запусков: `gh run watch <id> --exit-status --interval 20`, проверь артефакты: `gh release view auto-latest --json assets,url,body` и скачай `docradar_update.json` (`gh release download auto-latest -p docradar_update.json -D <temp>`) — версия/билд/SHA-256 должны совпадать с ассетами.
5. Проверь, что версия в `pubspec.yaml` и `lib/core/app_version.dart` совпадает (тест `update_service_test.dart` это проверяет), иначе автообновление не увидит новую сборку.
6. Не оставляй временные файлы логов в репозитории; `git status` должен быть чистым после коммита.
