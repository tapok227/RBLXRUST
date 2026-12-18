# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-19
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «chore(agents): user acceptance for feel phases, Sonnet default, no coordinator; combat phase 3.5 (FPS, feel)»

## Эта сессия (только правила, код не менялся)
- Разбор трёх прошлых сессий: 75% токенов ушло на Opus (координатор + фазы 2a/2b/3 со средним контекстом ~190k), фазы приняты без игры пользователя.
- Правила: приёмка пользователем фаз про ощущение/UI/FPS (без push до ответа, фаза до ~5 изменений) — `00_core_workflow.md`; режим работы (Sonnet по умолчанию, одна сессия — одна фаза, потолок ~150k, разведка субагентом) — `CLAUDE.md`; `phase-plan` — без координатора. `.claude/settings.json`: `model: sonnet`, `deny` браузер/Chrome/computer-use.
- Пользователь: фаза 3 на ощупь сырая, **низкий FPS** -> в `COMBAT_PLAN.md` добавлены фазы 3.5a (FPS, Opus) и 3.5b (ощущение по замечаниям, Sonnet).

## Сделано ранее (Фаза 3, проверено в Studio числами, пользователем не принято)
- Greybox-модели: `configs/WeaponModels` (Handle, `Muzzle`, `AimPoint`), `Combat/WeaponModelFactory` (`Assets.Weapons.<Asset>` или greybox; ракетница — `FallbackModels`). Оружие в руке теперь у всех стволов (`ProjectileController`, атрибут `EquippedItemId`); Tool по-прежнему нет.
- `Combat/FirstPerson`: с оружием из `configs/WeaponFeel` — `LockFirstPerson`, без крестика и курсора (при открытом UI курсор свободен), ADS на ПКМ (FOV, чувствительность, клиентский разброс), отдача камеры дельтой поверх CameraModule (паттерн x`RecoilScale` + шум, в очереди возврат медленнее), flinch по `HealthChanged`, слабый head bob. `Combat/Viewmodel` (hip/ADS, sway, bob, позы спринта/перезарядки, откат), `Combat/ShotFx` (вспышка + PointLight, звук; чужие — по `ProjectileSpawn`/NPC `AttackEffect`, громкость/тон/задержка по дистанции).
- Старые `applyRecoilKick`/`CombatRecoil` удалены. Чистая математика — `shared/WeaponFeelMath` (+ `tests/WeaponFeelMath.spec.luau`).
- Сервер: `AimStateRequest` -> `Stamina.SetAiming` (шаг x`Config.ADS_SPEED_MULTIPLIER = 0.6`, спринт снимает прицел, атрибут `IsAiming`). `loadout` кладёт 6 стволов с 1-м лицом в хотбар.
- DevHook `feel(uid, cmd, arg)` (Studio, Remote `DevFeel`): `report` / `select itemId` / `aim bool` / `burst n` — снимок клиента (FOV, ADS, отдача, viewmodel) + `ServerWalkSpeed`.

## Следующий шаг
- Новый чат на Opus: «фаза 3.5a из docs/COMBAT_PLAN.md» (сначала замер FPS). Затем 3.5b по замечаниям пользователя, потом Фаза 4.
- Звук выстрела — `impact_explosion_03.mp3` на высокой скорости (других ассетов нет); настоящие звуки — когда будут asset id. Рук у viewmodel нет.
- Старые 64 ошибки типов и `InventoryService` 740 строк — по списку в `git show 2212cdb:docs/HANDOFF.md`.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (64 в базе), rojo OK, `[TESTS] 68 passed, 0 failed`. Playtest (rbx-verifier): 1-е лицо + viewmodel у 6 стволов, ADS FOV 70->52 и шаг 16->9.6, очередь 15: камера +7° и возврат к исходному за 2 с (15 патронов списано), вспышка видна, flinch от `damage` есть, лук от бедра справа (центр свободен), при ADS — левее центра; Output без ошибок (посторонний шум `rbxassetid://203785492` — не наш).

## Подводные камни
- MCP видит Studio только при «MCP Ready» в статус-баре (заблокированный экран — пустой `list_roblox_studios`).
- Клиент не управляется из `execute_luau`: ADS/очередь — только DevHook `feel` (ЛКМ/ПКМ симулировать нельзя). Серверный `equip` не двигает хотбар клиента — используйте `feel select`.
- Отдача пишется в `camera.CFrame` дельтами (CameraModule берёт взгляд из него): не ставьте камеру `Scriptable` поверх, не дублируйте RenderStep `CombatFirstPerson`.
- Новое оружие (в т.ч. `loadout`) выдаётся с пустым магазином — сначала `reload`. DevHook `shoot` берёт магазин из первого слота с этим оружием, `reload` — только у экипированного.
- Литералы слотов из `type(v) == "table"` дают error-type полей (`Mag?`): кастуй `v.Id :: string`, `v.Count :: number`. Конфиги замораживай `Frozen.of(... :: T)`, не `table.freeze` (read-only типы).
- `InventoryService.AddItem` возвращает **остаток**; данные Studio сохраняются между запусками. `damage` с отрицательным числом не лечит.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
