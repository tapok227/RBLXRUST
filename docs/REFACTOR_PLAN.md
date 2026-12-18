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

## Фаза 6б — замороженные конфиги (`table.freeze` против типов), ~75 ошибок — ✅ сделана (база 138 -> 64; `Frozen.of`; остались `DefensePlacement:150–364` — `resolvedMount`, не решено инициализатором)
Модель: Sonnet / средняя, усилие: high — механическая замена по проверенному шаблону, но ~12 файлов и сотни вызовов; контроль — `check.ps1` (типы + Lune-тесты).

**Причина (проверено на luau-lsp, 2026-12-18).** `table.freeze(x)` возвращает тип, в котором все поля `read` и **нет индексатора**, а литералы расширяются до `string`. Поэтому результат не подходит ни к `BuildPieceConfig` (изменяемые поля, `Category: "Floor"|...`), ни к `{ [K]: V }`. Проверенные варианты:
- ❌ сделать поля типов `read` — литералы всё равно `string`, вложенные `{ wood = 1 }` без индексатора, `table.find` не принимает массив с read-индексатором;
- ❌ `table.freeze({...} :: T)` — freeze снова делает поля `read`;
- ✅ **обобщённая обёртка** `of<T>(t: T): T` (внутри `table.freeze(t :: any)`) **+ каст аргумента**: `of({...} :: T)`. Без каста не проходит запись с необязательными полями (`Opt: number?`) в `local x: T = of({...})`. С кастом проходят записи, словари, псевдонимы (`alias = sharedCfg`), массивы литералов, множества `{[string]: boolean}`, массивы записей.

**Шаг 1.** Новый модуль `src/shared/Frozen.luau` (`--!strict`): `Frozen.of<T>(t: T): T`, внутри — `return table.freeze(t :: any)`. Поведение в рантайме то же: freeze неглубокий и возвращает ту же таблицу. Вложенные таблицы, которые сейчас заморожены отдельно, остаются замороженными (каждый вызов `table.freeze` -> `Frozen.of`). Новые заморозки **не добавлять**.

**Шаг 2. Замена по файлам.** Правило: каждый `table.freeze(L)` с ошибкой -> `Frozen.of(L :: T)`, где `T` — ожидаемый тип в этом месте (поле типа, тип элемента словаря/массива, аннотация локала). Аннотации локалов оставить. Тип не известен — завести `export type` в `Types/*` рядом с родственными (не `any`). Число ошибок указано по базе:
- `configs/BuildingConfig` (11) — `BuildPieceConfig`, `BuildTierConfig`, `Cost`/`UpgradeCost` -> `{ [string]: number }`, `CanonicalPieceMap`, `PieceOrder :: { BuildPieceType }`, `TierOrder :: { BuildTier }`;
- `configs/Weapons` (10), `NPCs` (6), `Projectiles` (4), `Explosives` (2), `Defenses`, `Vendors`, `Recycling` (по 1, но внутри — вложенные записи `Offers`/`Outputs`);
- `Types/init.luau:118/153/160` — множества `{ [string]: boolean }`;
- `BuildingGeometry/Sockets` (6) — `{ BuildSocketDef }`, `Kind` литерал. Пустой `table.freeze({})` в строке 97 -> `Frozen.of({} :: { BuildSocketDef })`;
- `BaseSerializer:39/65/71` — карты и массив `MountSurface`;
- `Raid/RaidIntel:190/201/378/391/519/532` — массивы `{ ItemBatchEntry }`.
Только `table.freeze`, у которых **сейчас есть ошибка**: остальные (`Config.luau` 92, `SecurityService` 33, `CreativeService` 25…) не трогать, если `--all` по ним молчит.

**Шаг 3. Соседние ошибки (не `freeze`, но тот же класс «литерал расширился до `string`»).**
- `Raid/RaidIntel:608–681` — литералы в `table.insert(pieces, {...})` расширяются через дженерик. Вынести запись в локал с типом элемента `pieces` и вставить его.
- `DefensePlacement:150/179/202/245/288` (`resolvedMount = "Floor"` -> «ожидался `Mount`, получен `Mount?`») — сначала посмотреть объявление `resolvedMount`. Если правка не очевидна — оставить в базе и описать в HANDOFF.

**Инварианты.**
- Не менять значения и структуру конфигов, порядок ключей и псевдонимы (`TriangleFoundation = triangleFoundationCfg` — та же таблица).
- Не делать поля типов `read`: потребители (`BuildingValidator`, `BaseService`, `Raid*`) используют эти типы и для изменяемых записей.
- `Frozen` — в `src/shared`, без зависимостей (циклов `require` нет).
- Глубокую заморозку не вводить: это изменение поведения.

**Проверка.**
- После каждого файла: `python scripts/type_check.py --all`. Новых ошибок быть не должно, число в базе падает.
- В конце `check.ps1` зелёный, `--update-baseline`. Ожидается около 138 -> 65–70.
- Playtest через `rbx-verifier` (один короткий, т.к. конфиги грузятся на старте): сервер стартует без ошибок в Output, `BuildingConfig.Pieces.foundation` доступен, `table.isfrozen(BuildingConfig.Pieces)` и `table.isfrozen(BuildingConfig.Pieces.foundation)` — `true`, `Weapons`/`NPCs` загружаются.
- Готово: число ошибок в базе уменьшилось, playtest чистый, `HANDOFF.md` переписан, коммит и push.
