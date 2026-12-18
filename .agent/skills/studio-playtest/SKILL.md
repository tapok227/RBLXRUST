---
name: studio-playtest
description: Проверка изменений в Roblox Studio через MCP-сервер Roblox_Studio — выбор Studio, playtest, чтение Output, компактные проверки сцены через execute_luau, скриншоты. Используй после правок сетевых событий, физики, строительства, рейда и UI.
---

# Протокол проверки в Roblox Studio (MCP `Roblox_Studio`)

## Перед стартом
1. Rojo должен синхронизировать `src/` в открытый place: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/rojo_serve.ps1` в фоне (если уже запущен — скрипт просто сообщит об этом), затем Connect в плагине Rojo. Без этого Studio крутит старый код.
2. Используй **только** сервер `Roblox_Studio` (в Claude Code — `mcp__Roblox_Studio__*`). Дублирующий `roblox-studio` не вызывать.
3. Первый вызов в сессии — `list_roblox_studios`; полученный `studio_id` передавай во все остальные вызовы.

## Цикл проверки (один проход на задачу)
1. `get_studio_state` — убедись, что Studio в режиме Edit и нет запущенного Play.
2. Подготовка сцены (если нужна) — `execute_luau` с `datamodel_type = "Edit"`. Изменения `Workspace`/`Lighting` — **только в Edit**, никогда во время Play.
3. `start_stop_play` (`is_start = true`) -> подожди загрузку -> `get_console_output`.
4. Проверки состояния во время Play — компактные Lua-сниппеты через `execute_luau`, возвращающие короткую строку/таблицу (координаты, атрибуты, счётчики), а не дерево.
5. `start_stop_play` (`is_start = false`) — всегда останавливай Play в конце.

## Готовые сценарии — `scripts/playtest/` (см. его `README.md`)
- Сначала ищи готовый сниппет и передавай его в `execute_luau` как есть; суффикс файла = `datamodel_type` (`.edit.luau` / `.server.luau`).
- После любого рефакторинга/переноса модулей — всегда `require_all.edit.luau` (`failed=0`), затем доменный smoke.
- Новый сценарий пиши от `wait_player.server.luau`; прошёл и пригодится снова — сохрани в `scripts/playtest/` с «Expected: ...».
- `execute_luau` грузит свои копии модулей: состояние живого сервера проверяй через `Players`, `Workspace`, атрибуты и Output. Действия в живой игре (выдать предмет, урон, кровотечение, телепорт, последнее попадание) — только через `game.ServerStorage.DevHook:Invoke(cmd, {userId, ...})` (Studio, команды — `docs/PLACES.md`); не вызывай сервисы через `require`.
- Полигон для боя — `Workspace.TestRange` (кодом, `World/TestRange.luau`), в Studio игрок спавнится на нём.

## Экономия токенов
- `search_game_tree`: только с фильтром по пути/типу и `max_depth <= 2` — иначе мегабайты JSON. Для координат/размеров/атрибутов (в т.ч. `QA_TestArena`) — `execute_luau`.
- `get_console_output`: в отчёт бери только строки с `error`/`warn`/`Stack`/`[Server]`/`[Client]`, не весь лог.
- `screen_capture`: только если нужна визуальная проверка; опиши кадр 1–2 предложениями.
- Не сканируй дерево Studio в поисках ассетов — пути фиксированы в правиле `10_roblox_luau.md`.

## Итог
- Ошибки Output (`error`/красные стектрейсы) = не готово. Запиши в отчёт: какие сценарии проверены, что в Output, что не проверено.
