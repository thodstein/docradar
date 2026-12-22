---
name: "DocRadar Flutter quality"
description: "Проверка и качество кода DocRadar: flutter analyze/test, build_runner, форматирование, ловушки окружения и сборки; применять перед завершением любой задачи с кодом"
---

# Проверка качества DocRadar

1. Перед работой прочитай `AGENTS.md`, `PROGRESS.md`, `docs/AGENTS-MEMORY.md` и релевантные файлы.
2. Форматируй Dart через `dart format <файлы>` (OpenCode также форматирует автоматически через `.opencode/opencode.jsonc`). Не форматируй сгенерированный `lib/core/database/app_database.g.dart` вручную.
3. Проверки:
   - `flutter analyze --no-fatal-infos` — exit 0; отдельно считай ошибки/предупреждения по регулярке `(^|\s)(error|warning) - ` (их должно быть 0; info-предупреждения допустимы).
   - `flutter test --concurrency=2` — на этой машине дефолтный параллелизм файлов может зависнуть/упасть по потокам; использовать `--concurrency=2`. На Linux CI один PDFium-тест пропускается (`skip`), на Windows проходит.
   - `dart run build_runner build --delete-conflicting-outputs` — только если менялись Drift-таблицы/схема; миграции только версионированные, без пересоздания БД.
4. В PowerShell добавляй Flutter в PATH в той же команде: `$env:PATH = "D:\tools\flutter\bin;$env:PATH"`. Установлен JDK 21 (`D:\tools\jdk-21`) и обёртки `dart.cmd`/`flutter.cmd`/`java.cmd` в `C:\Users\thods\.local\bin` (может понадобиться новый shell/сервер).
5. Не обновляй без проверки компилятора пины `pdfrx: 2.4.8`, `image: 4.10.2`, `archive: ^4.0.9`, а также `printing`, `file_picker 13.6.3`, `desktop_drop 0.6.0`, `hotkey_manager 0.2.3`, `window_manager 0.5.2`, `tray_manager 0.5.3`, `flutter_local_notifications 23.2.0`, `image_picker 1.2.4`.
6. Инварианты: 100% локально/офлайн, никаких REST/облаков/телеметрии; только шифрованные блобы; нет `print()` в production; секреты/OCR/пути не логируются; временные файлы в изолированной temp-папке и удаляются в `finally`.
7. После правок обнови `PROGRESS.md`/`README.md` при необходимости, зафиксируй 0–3 факта через `project_learn`, проверь `git status` (не должно оставаться временных файлов). Commit/push — только по явной просьбе пользователя или если это предусмотрено заданием.
