---
name: "GitHub Actions CI triage"
description: "Диагностика и починка GitHub Actions (CI, Windows/Android сборки, релизы auto-build-* и auto-latest) через gh; применять при красном CI, отсутствии новой сборки в релизах или сломанной сборке"
---

# Диагностика CI и сборок DocRadar

1. Проверь запуски: `gh run list -L 8` (или `-w "Build Windows and Android"`, `-w CI`), релизы: `gh release list -L 10` / `gh release view auto-latest --json assets,body`. Для упавшего запуска: `gh run view <id> --log-failed` или `gh api repos/thodstein/docradar/actions/jobs/<job_id>/logs > fail.log` (в PowerShell может понадобиться файл и `Select-String`).
2. Если сборка зелёная, но в релизах нет новой сборки:
   - на `main` (push или ручной **Run workflow**) шаг `Publish per-build prerelease and update auto-latest (main)` должен создавать **отдельный** prerelease с тегом `auto-build-<version>-b<build>-<YYYYMMDD-HHMMSS>-<sha7>` (все 8 ассетов, актуальная дата) и обновлять rolling `auto-latest`. Условие шага — `if: github.ref == 'refs/heads/main'` (не ограничиваться `event_name == 'push'`).
   - Если в списке релизов только старый `auto-latest` — проверь лог job `Offline update package and GitHub Release`: шаг публикации должен быть ✓, а не skipped; `gh release list` должен показывать свежий `auto-build-*` сверху. `publishedAt` у `auto-latest` не меняется при `gh release upload --clobber` — это нормально, ориентируйся на новый `auto-build-*` и `updatedAt` ассетов/`released_at` в `docradar_update.json`. Старые `auto-build-*` чистятся автоматически (остаются последние 5).
   - Коммиты только с документацией/CI можно пушить с `[skip ci]`, чтобы не запускать 15-минутные сборки; после этого проверяй через `gh workflow run build-all.yml --ref main` и `gh run watch <id> --exit-status --interval 20`.
3. Типовые причины в DocRadar:
   - **Android**: `flutter_local_notifications 23`/`receive_sharing_intent`/`androidx.core` требуют `compileSdk 37` и `coreLibraryDesugaring` (`desugar_jdk_libs:2.1.4`); старые плагины (`desktop_drop` и др.) объявляют 33/34 — `android/build.gradle` (Groovy) после `afterEvaluate` выставляет `compileSdk 37` и отключает release `lintVital`. CI использует JDK 21.
   - **Windows**: MSVC 14.52/VS 2026 падает на `local_auth_windows` (`STL1011`, `<experimental/coroutine>`) — нужен `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS` в `windows/CMakeLists.txt` до `add_subdirectory(flutter)`.
   - **Тесты**: `flutter test --concurrency=2`; PDFium-рендер-тест пропускается на headless Linux (194 passed + 1 skipped на v1.2.0); `flutter analyze --no-fatal-infos` должен давать 0 errors/warnings.
   - **Сборка workflow**: `build-all.yml` запускается на push в `main`, тег `v*` и `workflow_dispatch`; job `publish` формирует `docradar_update.json` из версии `pubspec.yaml`, создаёт per-build prerelease и обновляет `auto-latest`; тег публикует обычный релиз.
4. После исправления запушь коммит (если есть разрешение), дождись завершения новых запусков: `gh run watch <id> --exit-status --interval 20`, проверь артефакты: `gh release view <new_tag> --json assets,url,body` и `gh release view auto-latest --json assets,body`, скачай `docradar_update.json` (`gh release download auto-latest -p docradar_update.json -D <temp>`) — версия/билд/SHA-256 должны совпадать с ассетами.
5. Проверь, что версия в `pubspec.yaml` и `lib/core/app_version.dart` совпадает (тест `update_service_test.dart` это проверяет), иначе автообновление не увидит новую сборку.
6. Не оставляй временные файлы логов в репозитории; `git status` должен быть чистым после коммита.
