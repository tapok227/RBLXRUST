# MyRobloxGame — инструкции для Claude Code

Общие правила проекта живут в `.agent/` (их же читает Antigravity). Здесь — только подключение и специфика Claude Code.
Не дублируй правила сюда: меняй исходник в `.agent/rules/`.

@.agent/rules/00_core_workflow.md
@.agent/rules/10_roblox_luau.md
@docs/HANDOFF.md

# Только для Claude Code
- `.agent/rules/05_antigravity.md` к Claude не относится (`grep_search`, `read_file`, `edit_file`, `manage_task` — инструменты Antigravity).
- **Поиск:** встроенный Grep с `glob: "*.luau"` и `path: "src"` (или конкретный файл); не ищи в `src/server/Vendor/`. Для сигнатур — шаблон `^(local )?function `.
- **Чтение:** Read с `offset`/`limit` (окно `<= 150` строк) по диапазону из `docs/CODEBASE_INDEX.md`; файлы `< 200` строк можно целиком.
- **Скилы** `.agent/skills/*` доступны через ссылку `.claude/skills` (если её нет — `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`). Workflow этапа — команда `/stage`.
- **Roblox Studio MCP:** сервер `Roblox_Studio` подключён в `.mcp.json` (инструменты `mcp__Roblox_Studio__*`); протокол — скил `studio-playtest`.
- **Оболочка:** PowerShell-инструмент — это Windows PowerShell 5.1 (правила выше в силе). Долгие команды — `run_in_background`, без опроса.
- **Перед завершением задачи:** обнови `docs/HANDOFF.md` (поле «Агент: Claude Code»).

# Делегирование субагентам (`.claude/agents/`) — экономия основного контекста
- **`rbx-verifier`** — `scripts/check.ps1` и playtest в Studio после правок. В промпте укажи, что менялось и нужен ли playtest.
- **`rbx-explorer`** — «где/кто/какие файлы», когда индекса и `docs/ARCHITECTURE.md` не хватает и нужно больше 2–3 поисков. Если место уже известно — читай сам.
- **Модель:** для чтения/аудита кода не запускай `general-purpose` без `model` (он наследует модель основной сессии): бери `rbx-explorer` (Haiku), а если нужен анализ — `general-purpose` с `model: "sonnet"`.
- Правки Luau и архитектурные решения остаются в основном контексте. Отчёт субагента — не доказательство: проверь ключевое место сам.

# Многофазные задачи (аудит -> фазы правок)
- Когда план/аудит записан в `docs/` (например, `docs/REFACTOR_PLAN.md`), каждую фазу делай в **новой сессии** (`context: "fresh"`): в бриф — путь к документу, номер фазы, критерий готовности.
- Две сессии не правят одно рабочее дерево одновременно: следующая фаза стартует после коммита предыдущей.
