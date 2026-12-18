# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-18
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «fix(types): drop 59 type errors — nil narrowing of upvalues/fields (phase 6, part 1)»

## Сделано
- Фаза 6 (часть 1): `types/baseline.json` 197 -> **138**. Правки без смены поведения: потерянное сужение `T?` для upvalue/полей — локальные копии (`xLive = x :: T`, `local part = rec.Field`) в `BlueprintController`, `GatheringController`, `ExtractionController`, `LootController`, `WorldEventController`, `MovementController`, `SurvivalHudController`, `RecyclerController`, `Raid/RaidEvents`, `RaidStash`, `RaidPlacement`, `NpcCombat`, `Traps`, `ToolCupboardRemote`, `VendorService`; `FilterDescendantsInstances = zoneParts :: any` (`{BasePart}` не приводится к `{Instance}`).
- Playtest не делался: правки — замена обращений к тем же значениям через локальные переменные.

## Следующий шаг (оставшиеся 138 по файлам)
- **Главная причина (~70): `table.freeze({...})` даёт `{ read X: ... }`, а типы (`BuildPieceConfig`, `NPCConfig`, `WeaponConfig`…) требуют изменяемые поля + узкие литералы (`Category: string` вместо `"Floor"|...`) + `Cost: {[string]: number}`.** Затронуты `configs/BuildingConfig` (11), `Weapons` (10), `NPCs` (6), `Projectiles` (4), `Explosives` (2), `Defenses`, `Vendors`, `Recycling`, `Types/init:118/153/160` (маппинги `{[string]: boolean}` из замороженных таблиц), `BuildingGeometry/Sockets` (6), `BaseSerializer` (5), `RaidIntel` 610–681 (22, `string` -> литеральные `PieceType/Tier/Category`), `DefensePlacement` (6).
  Варианты: (а) в `Types.luau` объявить поля `read` (`{ read Name: string, ... }`) — тогда freeze совместим, но менять придётся все потребители, которые пишут в конфиги (проверить grep'ом); (б) убрать `: BuildPieceConfig` с локалов и экспортировать `table.freeze(...) :: Map` через `::`-каст на уровне модуля; (в) выписывать литералы `"Floor" :: Category`. Нужен план на Opus (BuildingConfig — самый зависимый: `BuildingController`, `BuildingValidator`, `BaseService`, `Raid*`, `BaseBlueprints`, `BuildingGeometry/*` и др.).
- `RaidService` (18) / `BaseService:458`: `Mode`/`TargetUserId` отсутствуют в ключе `t2 | {[string]: t1}` — payload из JSON-подобного `Teleport data` без типа; нужен тип данных телепорта + проверки (затрагивает сеть, не механика).
- `ProfileSession` (7), `init.*.luau` (3), `Janitor` (3): `Cannot call *error-type* in union` — вероятно, неверные аннотации функций/ProfileStore-типов.
- `TeleportOptions.ReservedServerAccessCode read-only` (3: `TeleportService`, `RaidDefender`, `RaidRemotes`) — расхождение с `types/globalTypes.d.luau`; править определение, не код.
- `BaseBlueprints` (7), `RaidRemotes:277` (`~nil`), `Traps`/`BasePieces:148` и т.п. — точечные.
- Ещё > 600 строк на сервере (вне фаз): `RaidIntel` 919, `SurvivalService` 731, `CombatService` 719, `BaseUpkeep` 719, `BaseBlueprints` 702, `RaidExplosives` 679, `RecyclerService` 619, `InventoryService` 613.
- `docs/ARCHITECTURE.md` ~25,5 КБ (лимит 25) — переписать разделы, а не дописывать.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (0 новых, 138 в базе), rojo build OK, `[TESTS] 37 passed, 0 failed`.

## Подводные камни
- luau-lsp не держит сужение `T?` для upvalue-переменных и полей после вызовов/в замыканиях: `if not x then return end` не помогает — берите локальную копию (`local xLive = x :: T`). Selene ругается на shadowing, поэтому новое имя.
- Lune: `fs.*` уступает (yield) — в метаметодах харнеса файловую систему не трогать. `luau.load` берёт только собственные поля `environment` (`table.clone`).
- Клиентские подмодули: скалярное состояние только через `State.x`; API контроллера — `Bind(controller)`. `DefenseState.RaidHooks` / `BaseState.RaidHooks` — мутировать поля, не переприсваивать.
- Ключ `types/baseline.json` содержит путь: при переносе кода сверяй мультимножество сообщений до/после и лишь затем `--update-baseline`.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
