# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-18
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «wip: combat phase 2b — magazines, reload, sprint-fire lock, crouch (playtest pending)»

## Сделано (Фаза 2b, код; playtest НЕ проведён)
- Магазин в `Slot.Mag` (только сервер; `DataVersion 10`, шаг миграции — no-op, проверка в `Serialization.deserializeInventory`). Чистые функции — `shared/MagazineMath.luau` (+ `tests/MagazineMath.spec.luau`). Удаление слота с оружием (`ConsumeSlot`, `RemoveItem`, `ClearInventory` -> рюкзак) возвращает патроны россыпью.
- `Combat/Magazines.luau`: `ReloadRequest`/`CheckMagRequest` -> `WeaponStateSync` (примерный уровень); перезарядка на `Heartbeat`, патроны из инвентаря списываются в конце под `RunLocked "AttackAmmo"`; прерывается сменой слота/смертью/телепортом; дробовик по патрону, выстрел прерывает дозарядку.
- `CombatService`: огнестрел тратит патрон из магазина; спринт + `SprintToFireDelay` блокируют выстрел (`Stamina.IsFireLockedBySprint`).
- Присед: `Stamina.SetCrouching` (`CrouchStateRequest`, атрибут `IsCrouching`, скорость x0.5, спринт снимает присед). Клиент `Combat/WeaponState.luau`: `R`/`T`/`C`, `CameraOffset`; **крафт переехал с `C` на `Q`**.
- `Combat/Wounds.luau`: ранения от пуль и стрел (`hunting_bow.BleedChance = 0.35`).
- DevHook: `equip`, `reload`, `mag`, `sprint`, `crouch`, `container`. Таблица — `docs/BALANCE.md`.

## Следующий шаг
- **Playtest 2b** (Studio + `rojo serve`, MCP `Roblox_Studio` должен видеть Studio — в этой сессии `list_roblox_studios` был пуст): 10 сценариев — loadout -> equip -> reload -> стрельба до пустого -> быстрая перезарядка (MagSize+1, ammo -6) -> прерывание сменой слота -> выстрел во время перезарядки -> спринт -> присед (8/16) -> дробовик по патрону -> смерть с полупустым магазином (в рюкзаке C+R патронов). После PASS — коммит `feat(combat): magazines, reload, sprint-fire lock, crouch (combat phase 2b)` и отметка 2b в «Статус» `docs/COMBAT_PLAN.md`.
- Затем Фаза 3 (ощущение на клиенте). У оружия нет моделей Tool — greybox в `Assets.Weapons` (Фаза 3).

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (64 в базе), rojo OK, `[TESTS] 59 passed, 0 failed`. Playtest 2b — не проведён.

## Подводные камни
- Новое оружие (в т.ч. `loadout`) выдаётся с пустым магазином — сначала `reload`. DevHook `shoot` берёт магазин из первого слота с этим оружием, `reload` — только у экипированного (`equip`).
- Литералы слотов из `type(v) == "table"` дают error-type полей и ломают присвоение `Slot` (из-за `Mag?`): кастуй `v.Id :: string`, `v.Count :: number`.
- `InventoryService.AddItem` возвращает **остаток**; данные Studio сохраняются между запусками.
- `execute_luau` грузит свои копии модулей: действия в живой игре — только через `ServerStorage.DevHook`.
- `Humanoid.Died` не срабатывает у заякоренного гуманоида без `HumanoidRootPart` — следить за `HealthChanged`.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
