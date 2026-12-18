# План улучшения архитектуры (2026-12-17)

> Каждую фазу — в **отдельной сессии** (Claude Code: `context: "fresh"`; Antigravity: новый чат). В бриф: путь к этому файлу, номер фазы, критерий готовности. Следующая фаза — после коммита предыдущей.
> Инструменты фазы: `scripts/luau_deps.py` (карта зависимостей вместо чтения монолита целиком), `scripts/verify_split.py` (ни одна строка не потеряна), playtest — только через субагента `rbx-verifier`.
> Модель и усилие для фазы — строка `Модель:` под заголовком (правило в `.agent/rules/00_core_workflow.md`).
> Общий критерий готовности каждой фазы: `scripts/check.ps1` = OK, playtest без ошибок в Output (скил `studio-playtest`), `docs/ARCHITECTURE.md` и `docs/CODEBASE_INDEX.md` обновлены, поведение не изменилось (чистый рефакторинг).

## Состояние
- 70 модулей, ~43 тыс. строк (без `Vendor/`). Правило `< 600` строк нарушают **25 файлов** (см. `docs/CODEBASE_INDEX.md`).
- Сильные стороны: сервер авторитетен, единые точки входа, `SecurityService` (rate-limit, `IsFiniteNumber`, `IsValidVector3`, транзакционные локи), имена Remote в `Net.luau`, контент в `configs/`, миграции `PlayerData`, selene/stylua чистые.
- Главная проблема для работы агентов: монолиты 1,4–3,4 тыс. строк — любой агент тратит контекст на их чтение и чаще ошибается при правках.

## Фаза 1 — `RaidService.luau` (3381) -> подмодули `Services/Raid/` — ✅ готово
Модель: Opus / сильная, усилие: high — общее состояние рейда и инварианты сессий.
По образцу уже вынесенных `RaidExplosives`/`RaidIntel`/`RaidOutpost` (зависимости через `deps`):
- `RaidSession.luau` — запись сессии, старт/финиш/провал/cleanup, таймер (`createRaidSessionRecord`, `startRaidSession`, `finishRaidSession`, `failRaidSession`, `cleanupSession`, `startSessionTimerLoop`).
- `RaidStash.luau` — экстракшен тайника и TC-hack (`startStashExtraction`…`completeStashExtraction`, `startTcHack`, `markTcCaptured`, `cancelTcHack`).
- `RaidPieces.luau` — модели и урон построек цели (`spawnRaidTargetBase`, `createRaidPieceModel`, `destroyRaidPiece`, `updatePieceDamageBillboard`, `DamageRaidPiece`).
- `RaidDefender.luau` — тревога и защитник (`dispatchAlarmToOnlinePlayer`, `onRaidAlarmResponse`, `attachDefenderToSession`, `grantDefenderCombatKit`, отчёты обороны).
- `RaidRemotes.luau` — все `on*Request` обработчики.
- В `RaidService.luau` остаются публичный API и `Init()` (цель `< 600` строк).

## Фаза 2 — `DataService.luau` (2153) — ✅ готово
Модель: Opus / сильная, усилие: high — миграции `PlayerData`, ошибка = потеря сохранений.
- `Services/Data/Serialization.luau` — `serialize*/deserialize*` (база, чертежи, логи обороны).
- `Services/Data/Migrations.luau` — `MigrateProfileData` и шаги `vN -> vN+1`.
- В `DataService` — жизненный цикл профилей, API, `Init()`.

## Фаза 3 — сервер: `NPCService` (1831), `BuildingValidator` (1787), `BaseService` (1731), `DefenseService` (1471), `LootService` (1164), `VendorService` (1007) — ✅ готово
Модель: Opus / сильная, усилие: medium — много файлов, но перенос по карте `luau_deps.py` и сверка `verify_split.py`.
- `NPCService`: модели (`build*Model`) -> `NPC/NpcModels.luau`, ИИ (`step*`) -> `NPC/NpcBrain.luau`.
- `DefenseService`: `tick*` по типам ловушек -> `Defense/Traps.luau`, `Defense/Turrets.luau`.
- `VendorService`: постройка моделей NPC/станций -> `Vendor/VendorModels.luau` (не путать с `src/server/Vendor/` — назвать папку `Vendors/`).
- `BuildingValidator`, `BaseService`, `LootService` — по группам функций из индекса.

## Фаза 4 — клиент и shared: `BuildingController` (1953), `RaidController` (1388), `BuildingGeometry` (1807), `Types` (1006) и контроллеры 670–950 строк — ✅ готово
Модель: Opus / сильная, усилие: medium — перевод скалярного состояния в `State.x`.
- Контроллеры: UI-построение -> `Controllers/<Name>/UI.luau`, ввод/рендер-цикл — отдельно.
- `Types.luau`: разбить по доменам (`Types/Inventory.luau`, `Types/Base.luau`, `Types/Raid.luau`), `Types.luau` реэкспортирует — импорты не меняются.

## Фаза 5 — автотесты чистой логики — ✅ готово (37 тестов, см. `tests/README.md`)
Модель: Sonnet / средняя, усилие: medium — новый код вне `src/`, результат проверяется сам (тест проходит или падает).
- Добавить [Lune](https://github.com/lune-org/lune) в `rokit.toml` и `tests/*.spec.luau` для модулей без зависимостей от DataModel: `BaseSerializer` (round-trip + квантизация), `Ballistics`, `BuildingGeometry`, `Migrations`, расчёты `BaseUpkeep`.
- Подключить прогон в `scripts/check.ps1` (`[TESTS] X passed`), обновить `rbx-verifier`.

## Мелочи (можно в любой фазе)
- `docs/ARCHITECTURE.md` ~22 КБ при лимите 25 КБ — после фаз 1–4 переписать разделы под новые подмодули, а не дописывать.

## Фаза 6 — ошибки типов (`types/baseline.json`, 197 -> 138 на 2026-12-18) — 🟡 частично (оставшиеся группы — см. `docs/HANDOFF.md`)
Модель: Sonnet / средняя, усилие: high — правки типов без изменения поведения, контроль — `check.ps1` (типы + Lune-тесты). Группу `BuildingConfig` (`table.freeze` против типов) сначала спланировать на Opus.
- Больше всего: `configs/BuildingConfig` (заморозка `table.freeze` против типов с изменяемыми полями), `BuildingController`, `BuildingValidator`, `RaidService`/`Raid/*`, `BaseService`.
- Цикл: `python scripts/type_check.py --all` -> исправить группу (без изменения поведения) -> `check.ps1` -> `--update-baseline` (число должно только уменьшаться).
