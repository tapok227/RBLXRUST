# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-18
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «refactor(server): split six server monoliths into submodules (phase 3)»

## Сделано
- Фаза 3 `docs/REFACTOR_PLAN.md`: `NPCService` -> `NPC/` (Common, Models, Combat, Brain); `DefenseService` -> `Defense/` (State, Targeting, Traps, Turrets); `VendorService` -> `Vendors/VendorModels`; `LootService` -> `Loot/` (State, Poi, Remotes); `BuildingValidator` -> `Building/` (ValidatorShared, Sockets, PlacementChecks, TcReach, Stability, DefensePlacement); `BaseService` -> `Base/` (+ BaseState, BasePieces, BuildRemotes, RepairRemote, ToolCupboardRemote). Все шесть < 600 строк, публичный API не менялся.
- Тела функций перенесены дословно (`verify_split.py`: потери — только `export type`, `BuildingValidator.X` -> `<Подмодуль>.X` и `BindRaidHooks` -> мутация полей).
- `types/baseline.json`: 241 -> 241, те же ошибки, сменились только пути файлов.

## В работе
- —

## Следующий шаг
- Фаза 4 `docs/REFACTOR_PLAN.md` (клиент и shared) — в новой сессии. Ещё > 600 строк на сервере (вне фаз): `RaidIntel` 919, `SurvivalService` 731, `CombatService` 719, `BaseBlueprints` 702, `RaidExplosives` 679, `BaseUpkeep` 650, `RecyclerService` 619, `InventoryService` 613.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (0 новых, 241 в базе), rojo build OK.
- Studio (Edit): `require_all` -> `modules=81 failed=0` (фильтр «Vendor» в `require_all` пропускает и `Vendors/VendorModels`); API шести сервисов — функции, `RollLootTable` OK. Play: ошибок нет, 16 NPC и 6 моделей торговцев в мире (сторонний `rbxassetid://203785492` — несовпадение типа ассета, не из рефакторинга).

## Подводные камни
- Подмодулям нужен API своего сервиса -> `Bind(service)` в конце файла сервиса (`LootPoi/LootRemotes`, `BasePieces/BuildRemotes/RepairRemote/ToolCupboardRemote`); прямой `require` сервиса из подмодуля дал бы цикл.
- `DefenseState.RaidHooks` и `BaseState.RaidHooks` держатся по ссылке: `BindRaidHooks` мутирует поля, не переприсваивай таблицу. То же для прочих общих таблиц в `*State` / `NpcCommon`.
- `BuildingValidator` реэкспортирует функции из `Building/*`; внутри подмодулей вызывай `Sockets.X` / `PlacementChecks.X`, а не `BuildingValidator.X` (цикл).
- Ключ `types/baseline.json` содержит путь: при переносе кода сверяй мультимножество сообщений до/после и лишь затем `--update-baseline`.
- Порядок `require` в `Data/` и `Raid/` — см. `docs/ARCHITECTURE.md`. `execute_luau` в Play грузит свои копии модулей.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
