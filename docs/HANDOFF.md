# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-17
- **Ветка / последний коммит:** `main` / «chore: shared Antigravity + Claude Code setup» / «refactor(raid): split RaidService into Raid/ submodules (phase 1)»

## Сделано
- `docs/REFACTOR_PLAN.md`, фаза 1: `RaidService.luau` 3381 -> 527 строк. Вынесено в `Services/Raid/`: `RaidState` (типы, константы, общие таблицы, хелперы), `RaidDefender`, `RaidStash`, `RaidPieces`, `RaidLifecycle`, `RaidRemotes`, `RaidPlacement` (все < 600).
- Отклонения от плана: сессия — `RaidLifecycle.luau` (имя `RaidSession` занято типом); обработчики разбиты на `RaidRemotes` (терминал/телепорт) и `RaidPlacement` (стройка кибитки/C4), иначе > 600 строк; добавлен `RaidState`.
- Тела функций перенесены дословно (сверка строк с исходником). Изменены только связки: forward-декларации -> `local function`, обратные вызовы через `RaidStash.Bind` / `RaidRemotes.Bind`. Публичный API `RaidService` не изменился.
- `docs/ARCHITECTURE.md` (раздел RaidService) и `docs/CODEBASE_INDEX.md` обновлены.

## В работе
- —

## Следующий шаг
- Починить `session.EndsAt` (см. ниже), затем фаза 2 (`DataService`) — в новой сессии.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, rojo build OK.
- Playtest: сервер стартует без ошибок; studio-mock рейд на пресет-базе (15 построек, кибитка, урон, HUD, провал/cleanup) — Output чистый.
- Rojo обновлён до 7.8.0 (`rokit.toml`); плагин Rojo в Studio тоже должен быть 7.8.

## Подводные камни
- Баг, который был и до рефакторинга: `RaidPlacement.onPlaceExplosiveRequest` сравнивает `os.clock() >= session.EndsAt`, но поле `EndsAt` нигде не задаётся (и его нет в типе) -> ошибка при установке C4 в рейде. Чинить отдельным коммитом.
- Порядок `require` в `Raid/`: State -> Defender -> Stash -> Pieces -> Lifecycle -> Remotes/Placement -> RaidService. Не добавляй обратных `require`, используй `Bind(deps)`.
- `execute_luau` в Play грузит СВОИ копии модулей (отдельный кэш `require`): состояние реального сервера (профили, сессии) оттуда не видно.
- Инструменты Rokit — в `%USERPROFILE%\.rokit\bin` (скрипт `check.ps1` добавляет его в PATH сам).
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
