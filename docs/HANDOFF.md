# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-18
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «docs(handoff): agent tooling session summary»

## Сделано
- Экономия токенов: `scripts/luau_deps.py` (карта модуля вместо чтения целиком), `scripts/verify_split.py` (сверка переноса), строгая маршрутизация субагентов в `CLAUDE.md` (playtest — только `rbx-verifier`, широкий поиск — `rbx-explorer`).
- Библиотека сценариев `scripts/playtest/` (`require_all`, `data_api`, `raid_smoke`, заготовка), `scripts/rojo_serve.ps1`.
- Проверка типов: `luau-lsp` 1.71.0 (Rokit), `types/globalTypes.d.luau`, `scripts/type_check.py` с базой `types/baseline.json` (241 известная ошибка); шаг `[TYPES]` в `check.ps1` падает только на новых.

## В работе
- —

## Следующий шаг
- Фаза 3 `docs/REFACTOR_PLAN.md` (серверные монолиты) — в новой сессии; фаза 6 — снижение базы ошибок типов.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (0 новых, 241 в базе), rojo build OK. Повторно внесённый баг `session.EndsAt` ловится как новая ошибка.
- Studio (Edit): `require_all` -> `modules=59 failed=0`; `data_api` -> все API `function`, `mig=true:9`.

## Подводные камни
- Порядок `require` в `Data/`: State -> Serialization -> BaseSerialization -> Migrations -> RaidRegistry -> ProfileSession -> DataService. Подмодули не требуют `DataService` (нет циклов).
- Общие изменяемые таблицы живут в `DataState` и используются по ссылке-алиасу — не переприсваивай их (`Profiles = {}`), только мутируй.
- `RegisterRaidableBase`, `AppendDefenseLog`, геттеры/сеттеры полей остались в `DataService` (им нужен `GetData`).
- Порядок `require` в `Raid/`: State -> Defender -> Stash -> Pieces -> Lifecycle -> Remotes/Placement -> RaidService.
- `execute_luau` в Play грузит СВОИ копии модулей (отдельный кэш `require`): состояние реального сервера оттуда не видно.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
