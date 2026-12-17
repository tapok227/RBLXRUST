# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-18
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «refactor(client,shared): split client controllers, Types and BuildingGeometry (phase 4)»

## Сделано
- Фаза 4 `docs/REFACTOR_PLAN.md`. Shared: `Types.luau` -> `Types/init.luau` (+ `Inventory`, `Base`, `Combat`, `Raid`, реэкспорт типов — импорты не менялись); `BuildingGeometry.luau` -> `BuildingGeometry/init.luau` (+ `Common`, `Sockets`, `Overlap`, `Visuals`, `StructureModels`, `DeployableModels`, `DefenseModels`).
- Клиент: `BuildingController` -> `Building/`, `RaidController` -> `Raid/`, `ToolCupboardController` -> `ToolCupboard/`, `ProjectileController` -> `Projectile/`, `CraftingController` -> `Crafting/`, `VendorController` -> `Vendor/`, `CombatController` -> `Combat/`. Все файлы клиента/shared < 600 строк, публичный API не менялся.
- Тела функций перенесены дословно; изменения — только `x` -> `State.x` для переприсваиваемого состояния, пути `require` (`script.Parent.Parent.X`), `BuildingGeometry.X` -> `<Подмодуль>.X` и `CreateModel` -> три `*.Build` (ветки `if/elseif` те же).
- `types/baseline.json`: 241 -> 197 (те же старые ошибки на новых путях; 41 «could be nil» ушли — поля `State.x` уточняются после присваивания).

## В работе
- —

## Следующий шаг
- Фаза 5 `docs/REFACTOR_PLAN.md` (Lune-тесты) — в новой сессии. Ещё > 600 строк на сервере (вне фаз): `RaidIntel` 919, `SurvivalService` 731, `CombatService` 719, `BaseBlueprints` 702, `RaidExplosives` 679, `BaseUpkeep` 650, `RecyclerService` 619, `InventoryService` 613.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (0 новых, 197 в базе), rojo build OK.
- Studio (Edit): все модули `Shared` грузятся (33/0); `CreateModel` для 15 типов — `PrimaryPart` есть; `GetPieceSockets("foundation")` = 6. Play: «failed to load» нет, ошибок из `Controllers/*`/`Shared/*` нет, GUI Building/Raid/ToolCupboard/Crafting/Vendor/Crosshair на месте (сторонний `rbxassetid://203785492` — не из рефакторинга).

## Подводные камни
- Клиентские подмодули: скалярное состояние только через `State.x` (`local State = require(...<X>State)`); таблицы и константы можно алиасить локально. API контроллера — `Bind(controller)` в конце файла контроллера; прямой `require` контроллера из подмодуля дал бы цикл.
- `Types/` и `BuildingGeometry/` — `init.luau` с дочерними модулями; доменные модули типов возвращают `{}`. Новый общий тип клади в доменный файл и добавь `export type X = <Домен>Types.X` в `Types/init.luau`.
- `DefenseState.RaidHooks` / `BaseState.RaidHooks` держатся по ссылке — мутировать поля, не переприсваивать.
- Ключ `types/baseline.json` содержит путь: при переносе кода сверяй мультимножество сообщений до/после и лишь затем `--update-baseline`.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
