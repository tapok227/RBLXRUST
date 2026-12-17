---
name: studio-playtest
description: Проверка изменений в Roblox Studio через MCP-сервер Roblox_Studio — выбор Studio, playtest, чтение Output, компактные проверки сцены через execute_luau, скриншоты. Используй после правок сетевых событий, физики, строительства, рейда и UI.
---

# Протокол проверки в Roblox Studio (MCP `Roblox_Studio`)

## Перед стартом
1. Rojo должен синхронизировать `src/` в открытый place: `rojo serve` (плагин Rojo в Studio — Connect). Без этого Studio крутит старый код.
2. Используй **только** сервер `Roblox_Studio` (в Claude Code — `mcp__Roblox_Studio__*`). Дублирующий `roblox-studio` не вызывать.
3. Первый вызов в сессии — `list_roblox_studios`; полученный `studio_id` передавай во все остальные вызовы.

## Цикл проверки (один проход на задачу)
1. `get_studio_state` — убедись, что Studio в режиме Edit и нет запущенного Play.
2. Подготовка сцены (если нужна) — `execute_luau` с `datamodel_type = "Edit"`. Изменения `Workspace`/`Lighting` — **только в Edit**, никогда во время Play.
3. `start_stop_play` (`is_start = true`) -> подожди загрузку -> `get_console_output`.
4. Проверки состояния во время Play — компактные Lua-сниппеты через `execute_luau`, возвращающие короткую строку/таблицу (координаты, атрибуты, счётчики), а не дерево.
5. `start_stop_play` (`is_start = false`) — всегда останавливай Play в конце.

## Экономия токенов
- `search_game_tree`: только с фильтром по пути/типу и `max_depth <= 2` — иначе мегабайты JSON. Для координат/размеров/атрибутов (в т.ч. `QA_TestArena`) — `execute_luau`.
- `get_console_output`: в отчёт бери только строки с `error`/`warn`/`Stack`/`[Server]`/`[Client]`, не весь лог.
- `screen_capture`: только если нужна визуальная проверка; опиши кадр 1–2 предложениями.
- Не сканируй дерево Studio в поисках ассетов — пути фиксированы в правиле `10_roblox_luau.md`.

## Итог
- Ошибки Output (`error`/красные стектрейсы) = не готово. Запиши в отчёт: какие сценарии проверены, что в Output, что не проверено.
