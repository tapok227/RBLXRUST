---
description: Правила, специфичные для Antigravity (инструменты grep_search/read_file/edit_file/run_command, MCP-схемы, лимиты контекста)
---

# Только для Antigravity
- **Поиск:** `grep_search` или `Select-String` в `run_command` с ограничением вывода `| Select-Object -First 60` (иначе плодятся файлы в `.system_generated`). ЗАПРЕЩЕНО `Get-ChildItem -Recurse` по `src/` и корню — вместо этого `docs/ARCHITECTURE.md` и `docs/CODEBASE_INDEX.md`.
- **`read_file`:** строго с `StartLine`/`EndLine` (`EndLine - StartLine <= 150`), `<= 2` файлов за ход. Без диапазона — только файлы `< 200` строк.
- **`edit_file`:** блоки до 40–60 строк, не заменяй куски по 200+ строк (промахи по отступам).
- **Схемы MCP:** никогда не читай `.json`-описания инструментов из `.gemini/` (`.gemini/antigravity/mcp/...`).
- **Plan Mode:** handoff в `exit_plan_mode` — до 700 слов (карта `Файл:StartLine-EndLine -> что изменить` + инварианты); после выхода не перечитывай разобранные в плане диапазоны.
- **Фоновые задачи:** не опрашивай `manage_task(Action="status")` в цикле — жди уведомления.
- **Размер чата:** в конце длинного чата (`> 250K`) сначала обнови `docs/HANDOFF.md`, затем новый чат.
- **Глобальные правила** `~/.gemini/GEMINI.md` (Revit/Horizun) к этому проекту не относятся — игнорируй их здесь.
