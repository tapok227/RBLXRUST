# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-17
- **Ветка / последний коммит:** `main` / «chore: shared Antigravity + Claude Code setup»

## Сделано
- Общий сетап двух агентов: правила разбиты на `.agent/rules/00_core_workflow.md` (общие), `05_antigravity.md` (только Antigravity), `10_roblox_luau.md` (стандарты Luau); workflow `.agent/workflows/stage_execution.md`; скил `studio-playtest`.
- Claude Code: `CLAUDE.md` (импорт правил), команда `/stage`, субагенты `rbx-verifier`/`rbx-explorer`, `.claude/settings.json`, MCP `Roblox_Studio` в `.mcp.json`.
- Скрипты: `scripts/check.ps1` (stylua + selene + rojo build), `scripts/update_codebase_index.py` -> `docs/CODEBASE_INDEX.md`, `scripts/setup_agent_links.ps1`.
- План рефакторинга монолитов — `docs/REFACTOR_PLAN.md`. Удалён дубль `docsPLAN.md` (актуальный — `docs/PLAN.md`).

## В работе
- —

## Следующий шаг
- `docs/REFACTOR_PLAN.md`, фаза 1 (разбить `RaidService.luau`) — в новой сессии.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, rojo build OK. Код `src/` не менялся, playtest не нужен.

## Подводные камни
- Инструменты Rokit — в `%USERPROFILE%\.rokit\bin` (скрипт `check.ps1` добавляет его в PATH сам).
- MCP Studio: только сервер `Roblox_Studio` (`%LOCALAPPDATA%\Roblox\mcp.bat`); перед playtest нужен `rojo serve` + Connect в плагине Rojo.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
- Глобальный `~/.gemini/GEMINI.md` содержит правила Revit/Horizun — Antigravity подмешивает их во все проекты; здесь они не действуют.
