# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-19
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «feat(combat): magazines, reload, sprint-fire lock, crouch (combat phase 2b)»

## Сделано (Фаза 2b, проверено в Studio)
- Магазин в `Slot.Mag` (только сервер; `DataVersion 10`, шаг миграции — no-op, проверка в `Serialization.deserializeInventory`). Чистые функции — `shared/MagazineMath.luau` (+ `tests/MagazineMath.spec.luau`). Удаление слота с оружием (`ConsumeSlot`, `RemoveItem`, `ClearInventory` -> рюкзак) возвращает патроны россыпью.
- `Combat/Magazines.luau`: `ReloadRequest`/`CheckMagRequest` -> `WeaponStateSync` (примерный уровень); перезарядка на `Heartbeat`, патроны из инвентаря списываются в конце под `RunLocked "AttackAmmo"`; прерывается сменой слота/смертью/телепортом; дробовик по патрону, выстрел прерывает дозарядку.
- `CombatService`: огнестрел тратит патрон из магазина; спринт + `SprintToFireDelay` блокируют выстрел (`Stamina.IsFireLockedBySprint`).
- Присед: `Stamina.SetCrouching` (`CrouchStateRequest`, атрибут `IsCrouching`, скорость x0.5, спринт снимает присед). Клиент `Combat/WeaponState.luau`: `R`/`T`/`C`, `CameraOffset`; **крафт переехал с `C` на `Q`**.
- `Combat/Wounds.luau`: ранения от пуль и стрел (`hunting_bow.BleedChance = 0.35`).
- DevHook: `equip`, `reload`, `mag`, `sprint`, `crouch`, `container`. Таблица — `docs/BALANCE.md`.

## Следующий шаг
- Фаза 3 по `docs/COMBAT_PLAN.md` (Opus, high): ощущение на клиенте — ADS, sway/bob, отдача камеры, без прицела; задержка после спринта уже совпадает с сервером (`WeaponState.CanFire`).
- У оружия нет моделей Tool — greybox в `Assets.Weapons` (Фаза 3). Старые 64 ошибки типов и файлы > 600 строк (`InventoryService` 740) — по списку в `git show 2212cdb:docs/HANDOFF.md`.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (64 в базе), rojo OK, `[TESTS] 59 passed, 0 failed`. Playtest 2b через rbx-verifier — 10/10 PASS (магазин до пустого, перезарядки 30/31, прерывание сменой слота, спринт, присед 8/16, дробовик по патрону, смерть: в рюкзаке C+R патронов).

## Подводные камни
- MCP видит Studio только при «MCP Ready» в статус-баре (заблокированный экран — пустой `list_roblox_studios`).
- DevHook `shoot`: манекен `Dummy_2` (Torso-риг) не имеет части по умолчанию — берите `Dummy_15`; `semi_rifle` после `loadout` не в хотбаре (`equip` только по слотам 1–6).
- Новое оружие (в т.ч. `loadout`) выдаётся с пустым магазином — сначала `reload`. DevHook `shoot` берёт магазин из первого слота с этим оружием, `reload` — только у экипированного (`equip`).
- Литералы слотов из `type(v) == "table"` дают error-type полей и ломают присвоение `Slot` (из-за `Mag?`): кастуй `v.Id :: string`, `v.Count :: number`.
- `InventoryService.AddItem` возвращает **остаток**; данные Studio сохраняются между запусками.
- `execute_luau` грузит свои копии модулей: действия в живой игре — только через `ServerStorage.DevHook`.
- `Humanoid.Died` не срабатывает у заякоренного гуманоида без `HumanoidRootPart` — следить за `HealthChanged`.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
