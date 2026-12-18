# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-18 (ночь)
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «docs(handoff): combat phases 0–2a done, next 2b»

## Сделано
- План реалистичной боёвки: `docs/COMBAT_PLAN.md` (решения по умолчанию: вид от 1-го лица, без прицела, одно HP + зоны, броня — позже).
- Фаза 0: `CombatService`/`SurvivalService` разбиты на `Services/Combat/*`, `Services/Survival/*` (все < 600).
- Фаза 1: полигон кодом `World/TestRange.luau` (Studio: спавн на полигоне, стойка-выдача, табло попаданий, движущаяся мишень, укрытие); `World/BasePlaceBootstrap.luau` для плейса `PlayerBase`; `ServerStorage.DevHook` (Studio) — `give/count/loadout/bleed/damage/teleport/shoot/lastHit`, описание в `docs/PLACES.md`.
- Фаза 2a: огнестрел — серверные пули с падением/сопротивлением (`Combat/Firearms.luau`, `shared/BulletMath.luau`, `configs/Ammo.luau`, `configs/HitZones.luau`), зоны Head/Thorax/Stomach/Arms/Legs, замедление от ног, кровотечение; новые `semi_rifle`, `assault_rifle`, `pump_shotgun`. Цифры — `docs/BALANCE.md`. В Studio проверено: винтовка в голову летальна, грудь 42/52, на 170 studs падение и урон по таблице.
- Агенты: `phase-plan` — усилие фазы задавать явно; `studio-playtest` — DevHook; принципы из pstack (MIT) в `00_core_workflow.md`; ручной скил `lessons-to-lint`; плагин `claude-platform` отключён в `.claude/settings.json`.

## Следующий шаг
- Фаза 2b по `docs/COMBAT_PLAN.md` (Opus, high), затем Фаза 3 (ощущение на клиенте: ADS, sway/bob, отдача камеры, присед, без прицела).
- У оружия нет моделей Tool (визуал есть только у ракетницы) — нужны greybox-модели в `Assets.Weapons` (Фаза 3).
- Старые 64 ошибки типов и файлы > 600 строк — по списку в `git show 2212cdb:docs/HANDOFF.md`.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (64 в базе), rojo OK, `[TESTS] 51 passed, 0 failed`. Playtest фаз 0/1/2a через rbx-verifier — OK.

## Подводные камни
- `InventoryService.AddItem` возвращает **остаток** (сколько не влезло), не добавленное; данные Studio сохраняются между запусками — инвентарь забивается, выстрелы без патронов молча отклоняются.
- `execute_luau` грузит свои копии модулей: действия в живой игре — только через `ServerStorage.DevHook`.
- `Humanoid.Died` не срабатывает у заякоренного гуманоида без `HumanoidRootPart` — следить за `HealthChanged`.
- Сессии через `start_session` нельзя запускать из хода, начатого уведомлением субагента: фазы шли субагентами с явными `model`/`effort`.
- `Frozen.of(L :: T)`: без каста `T` литералы расширяются до `string`. luau-lsp не держит сужение `T?` у upvalue/полей — берите локальную копию.
- Ключ `types/baseline.json` содержит путь: при переносе кода сверяй мультимножество сообщений до/после.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
