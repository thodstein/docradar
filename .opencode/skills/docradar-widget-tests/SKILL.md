---
name: "DocRadar widget tests"
description: "Когда пишешь или чинишь widget-тест Flutter для DocRadar: онбординг, создание/блокировка хранилища, навигация по экранам, тестовая обвязка"
---

## Когда применять

Новый или падающий `testWidgets` для `DocRadarApp` / `AppController`: UI-потоки онбординга, хранилища, блокировки, навигации.

## Порядок

1. Подключай общую обвязку `test/support/widget_harness.dart`: `MemoryKeyStore`, `newTestController(tmpRoot)`, `settle`, `waitUntil`, `idle`. Не создавай свой keystore и не трогай платформенный keychain.
2. В `setUp`: `EditableText.debugDeterministicCursor = true;` и `Directory.systemTemp.createTempSync('docradar_widget_')`; в `tearDown` верни `false` и удали каталог. Для десктопного потока задай `tester.view.physicalSize = const Size(1320, 900)` и `devicePixelRatio = 1.0` с `addTearDown(reset...)`.
3. Запусти приложение: `final controller = newTestController(tmpRoot); await tester.pumpWidget(DocRadarApp(controller: controller));`.
4. Дождись инициализации: `await waitUntil(tester, () => controller.stage != VaultStage.loading); await idle(tester, rounds: 4);` и только после этого можно `pumpAndSettle()`. Пока стадия `loading`, `pumpAndSettle`/`settle` крутятся на сплэш-спиннере (`CircularProgressIndicator`) и падают по таймауту.
5. После действий, запускающих асинхронную работу (создание хранилища, смена темы, вход по паролю): `await settle(tester, controller);` затем `idle`/`pumpAndSettle`. После навигации по экранам — `await idle(tester);`.
6. Никогда не вызывай `tester.runAsync(() => controller.init())` и не объединяй два UI-потока в одном файле — второй `init()` зависает в `rootBundle.loadString` (см. факт `tests` в `docs/AGENTS-MEMORY.md`). Один поток = один test-файл (`test/widget_test.dart`, `test/lock_widget_test.dart`).
7. Опирайся на реальные подписи UI: поля `Мастер-пароль` / `Повторите пароль`, кнопка `Создать хранилище`, заголовок `Ключ восстановления`, чекбокс и кнопка `Хранилище создано — перейти в приложение`, кнопка блокировки `Заблокировать`, экран `Хранилище заблокировано`, кнопка входа `Открыть хранилище`.

## Проверка

```powershell
$env:PATH = "D:\tools\flutter\bin;$env:PATH"
flutter test test/widget_test.dart test/lock_widget_test.dart
flutter test
```

Перед перезапуском после зависания убей осиротевшие процессы `flutter_tester` (`Get-Process | Where-Object { $_.ProcessName -match 'flutter_tester' } | Stop-Process -Force`).
