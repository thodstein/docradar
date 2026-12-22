# AGENTS.md

Короткие правила для агентов в репозитории DocRadar. Статус этапов, проверки и
известные ограничения сборки — в `PROGRESS.md`; память проекта — в
`docs/AGENTS-MEMORY.md`.

## Команды

Flutter/Dart не добавлены в PATH этой машины — в каждой команде PowerShell:

```powershell
$env:PATH = "D:\tools\flutter\bin;$env:PATH"
dart run build_runner build --delete-conflicting-outputs   # после правок Drift-схемы
flutter analyze
flutter test
```

## Правила работы

- Приложение на 100% локальное и офлайн: никаких облачных бэкендов, аналитики,
  телеметрии, внешних OCR/LLM или REST-вызовов.
- Ноль утечек открытого текста: только шифрованные блобы; временные файлы — в
  изолированных каталогах и чистятся в `finally`, при старте и Panic Lock; в
  production-коде нет `print()`, секреты и содержимое документов не логируются.
- Схему Drift менять только версионированными миграциями, без пересоздания БД.
- Не обновлять без проверки компилятора пины `pdfrx: 2.4.8`, `image: 4.10.2`,
  `archive: ^4.0.9` (см. `PROGRESS.md`).
- `docs/AGENTS-MEMORY.md` и `.opencode/skills/` — отслеживаемые файлы; не
  коммитить и не пушить без явной просьбы пользователя.

## Инструменты агента (`.opencode/`)

- `project_learn` — записать факт в `docs/AGENTS-MEMORY.md`; память
  автоматически подмешивается в каждый запрос через `context`-хук плагина
  `.opencode/plugins/learning.ts`.
- `project_learn_skill` — создать/обновить навык `.opencode/skills/<id>/SKILL.md`.
- `project_learn_config` — включить/выключить автообучение после сессий.
- Команда `/learn` — ручная дистилляция сессии; навык `self-learning` объясняет,
  что писать в память, навык или `AGENTS.md`.

## Максимальное выполнение (`/max`)

- Команда `/max <задача>` запускает полный цикл: обязательные субагенты
  (`researcher`/`explore`, `implementer`/`general`, затем `reviewer` и
  `verifier`), план в `todowrite`, реализация, форматирование, анализ, тесты,
  сборки/CI, уборка временных файлов, обновление `PROGRESS.md`/`README.md` и
  памяти. Скиллы: `max-execution`, `flutter-quality`, `ci-triage`,
  `web-research`, `self-learning`.
- Окружение: `D:\tools\flutter\bin` (Flutter/Dart), `D:\tools\jdk-21` (JDK 21),
  `C:\Users\thods\.local\bin` (`jq`, `clang-format`, `ktlint` при наличии,
  обёртки `dart.cmd`/`flutter.cmd`/`java.cmd`), глобальный `prettier`.
  Автоформатирование и веб-поиск настроены в `.opencode/opencode.jsonc` и
  глобальном `~/.config/opencode/opencode.jsonc` (провайдер `websearch` —
  Bing HTML без API-ключа).
- Не заканчивай задачу, пока все доступные проверки не прошли и не осталось
  незакоммиченных/незапушенных остатков, если пуш был запрошен.
