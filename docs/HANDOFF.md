# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-18
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «fix(types): Frozen.of for frozen configs — baseline 138 -> 64 (phase 6b)»

## Сделано
- Фаза 6б: новый `src/shared/Frozen.luau` (`Frozen.of<T>(t: T): T`); `table.freeze(L)` с ошибками типов -> `Frozen.of(L :: T)` в `configs/{BuildingConfig,Weapons,NPCs,Projectiles,Explosives,Defenses,Vendors,Recycling}`, `Config` (`Raid.Tiers`: `LaunchCost`/`DefenseBonus`/`PresetTcLoot`/`PresetBoxLoot`), `Types/init`, `BuildingGeometry/Sockets`, `BaseSerializer`. `RaidIntel`: литералы `table.insert(pieces, {...} :: SavedBuildPiece)`; `RaidDefender`: локал для `bonus.scrap`; `BuildingConfig`: `local canonical: BuildPieceType`.
- `types/baseline.json`: 138 -> **64**.

## Следующий шаг (оставшиеся 64)
- `DefensePlacement:150/179/202/245/288/364` (`resolvedMount`: «ожидался `Mount`, получен `Mount?`») — инициализатор не помог (откатил), нужен разбор типа `DefenseMountSurface`/аргумента.
- `RaidService` (18) / `BaseService:458`: `Mode`/`TargetUserId` в payload `Teleport data` без типа — нужен тип + проверки (сеть).
- `ProfileSession` (7), `init.*.luau` (3), `Janitor` (3): `Cannot call *error-type* in union` — аннотации функций/ProfileStore-типов.
- `TeleportOptions.ReservedServerAccessCode read-only` (3) — править `types/globalTypes.d.luau`.
- `BaseBlueprints` (7), `RaidRemotes:236/245/277`, `BaseSerializer:141/392` (`table.create`), `Net:99`, `Traps`/`BasePieces:148` и т.п. — точечные.
- Файлы > 600 строк вне фаз: `RaidIntel` 919, `SurvivalService` 731, `CombatService` 719, `BaseUpkeep` 719, `BaseBlueprints` 702, `RaidExplosives` 679, `RecyclerService` 619, `InventoryService` 613.
- `docs/ARCHITECTURE.md` ~25,7 КБ (лимит 25) — переписать разделы, а не дописывать.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (0 новых, 64 в базе), rojo build OK, `[TESTS] 37 passed, 0 failed`. Playtest — см. итог сессии.

## Подводные камни
- `Frozen.of(L :: T)`: без каста `T` литералы расширяются до `string`; `table.freeze` без обёртки даёт read-only тип без индексатора.
- luau-lsp не держит сужение `T?` для upvalue-переменных и полей (`bonus.scrap ~= nil` для словаря тоже): берите локальную копию.
- Lune: `fs.*` уступает (yield) — в метаметодах харнеса файловую систему не трогать.
- Клиентские подмодули: скалярное состояние только через `State.x`; API контроллера — `Bind(controller)`. `DefenseState.RaidHooks` / `BaseState.RaidHooks` — мутировать поля, не переприсваивать.
- Ключ `types/baseline.json` содержит путь: при переносе кода сверяй мультимножество сообщений до/после и лишь затем `--update-baseline`.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
