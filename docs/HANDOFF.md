# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-18 (вечер)
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «chore(agents): scope Studio MCP to rbx-verifier only»

## Сделано
- Разбор расхода токенов (фазы 6/6б): ~70% — постоянный стартовый контекст ~80 тыс./ход (промпт приложения + коннекторы), остальное — большие выводы `luau-lsp`/`type_check --all`.
- `scripts/type_check.py`: `--summary`, `--all --file <часть пути> [--max N]` (по умолчанию 60 строк), `--analyze <файл>` (черновики вне `src/`). `luau-lsp` напрямую не вызывать (правило в `00_core_workflow.md`).
- `Roblox_Studio` MCP перенесён из `.mcp.json` в `rbx-verifier.md` (`mcpServers`): в основной сессии его больше нет. Проверить в новой сессии, что верификатор видит Studio.
- Новый скил `.agent/skills/phase-plan` — таблица модель/усилие и запуск фаз вынесены из всегда загружаемых правил; CLAUDE.md: HANDOFF не перечитывать.
- Фаза 6б (прошлая сессия): `Frozen.of`, `types/baseline.json` 138 -> 64.

## Следующий шаг (оставшиеся 64)
- `DefensePlacement:150/179/202/245/288/364` (`resolvedMount`: «ожидался `Mount`, получен `Mount?`») — инициализатор не помог (откатил), нужен разбор типа `DefenseMountSurface`/аргумента.
- `RaidService` (18) / `BaseService:458`: `Mode`/`TargetUserId` в payload `Teleport data` без типа — нужен тип + проверки (сеть).
- `ProfileSession` (7), `init.*.luau` (3), `Janitor` (3): `Cannot call *error-type* in union` — аннотации функций/ProfileStore-типов.
- `TeleportOptions.ReservedServerAccessCode read-only` (3) — править `types/globalTypes.d.luau`.
- `BaseBlueprints` (7), `RaidRemotes:236/245/277`, `BaseSerializer:141/392` (`table.create`), `Net:99`, `Traps`/`BasePieces:148` и т.п. — точечные.
- Файлы > 600 строк вне фаз: `RaidIntel` 919, `SurvivalService` 731, `CombatService` 719, `BaseUpkeep` 719, `BaseBlueprints` 702, `RaidExplosives` 679, `RecyclerService` 619, `InventoryService` 613.
- `docs/ARCHITECTURE.md` ~25,7 КБ (лимит 25) — переписать разделы, а не дописывать.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (64 в базе), rojo build OK, `[TESTS] 37 passed, 0 failed`. Код игры не менялся — playtest не нужен.

## Подводные камни
- `Frozen.of(L :: T)`: без каста `T` литералы расширяются до `string`; `table.freeze` без обёртки даёт read-only тип без индексатора.
- luau-lsp не держит сужение `T?` для upvalue-переменных и полей (`bonus.scrap ~= nil` для словаря тоже): берите локальную копию.
- Lune: `fs.*` уступает (yield) — в метаметодах харнеса файловую систему не трогать.
- Клиентские подмодули: скалярное состояние только через `State.x`; API контроллера — `Bind(controller)`. `DefenseState.RaidHooks` / `BaseState.RaidHooks` — мутировать поля, не переприсваивать.
- `type_check.py`: сообщения luau-lsp многострочные, в ключ попадает только первая строка («Expected this to be») — полный текст даёт `--analyze <файл>`.
- Ключ `types/baseline.json` содержит путь: при переносе кода сверяй мультимножество сообщений до/после и лишь затем `--update-baseline`.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
