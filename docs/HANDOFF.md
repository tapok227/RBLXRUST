# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-18
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «test: Lune unit tests for pure logic (phase 5) and per-phase model/effort rule»

## Сделано
- Фаза 5 `docs/REFACTOR_PLAN.md`: Lune 0.11.2 в `rokit.toml`; `tests/run.luau` (раннер), `tests/lib/harness.luau` (виртуальный DataModel из `default.project.json`, моки модулей), `tests/lib/expect.luau`; спеки `BaseSerializer`, `Ballistics`, `BuildingGeometry`, `Migrations`, `BaseUpkeep` — 37 кейсов. Описание — `tests/README.md`.
- `scripts/check.ps1`: шаг 5 `[TESTS] N passed, M failed` (падение тестов = FAIL). `rbx-verifier` знает про `[TESTS]`.
- Правило «модель и усилие на каждую фазу» — таблица в `.agent/rules/00_core_workflow.md` (Контекст), применение для Claude — `CLAUDE.md` (Многофазные задачи). В `REFACTOR_PLAN.md` у фаз 1–6 проставлены строки `Модель:` и статусы.
- Код `src/` не менялся.

## В работе
- —

## Следующий шаг
- Фаза 6 `REFACTOR_PLAN.md` (ошибки типов, 197) — новая сессия, Sonnet, усилие high.
- Ещё > 600 строк на сервере (вне фаз): `RaidIntel` 919, `SurvivalService` 731, `CombatService` 719, `BaseUpkeep` 719, `BaseBlueprints` 702, `RaidExplosives` 679, `RecyclerService` 619, `InventoryService` 613.
- `docs/ARCHITECTURE.md` уже ~25,5 КБ (лимит 25) — переписать разделы, а не дописывать.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, types OK (0 новых, 197 в базе), rojo build OK, `[TESTS] 37 passed, 0 failed`.
- Playtest не нужен: `src/` не менялся.

## Подводные камни
- Lune: `fs.*` уступает (yield) — в метаметодах харнеса файловую систему не трогать (дерево сканируется заранее). `luau.load` берёт только собственные поля `environment`, без `__index` — окружение модуля плоское (`table.clone`).
- Мок ставится до первого `require` модуля в спеке; кэш — на файл-спеку.
- Миграции: профиль с `Version = 1` пропускает шаг v0->v1 (починку `Stats`) — так и задумано, тест это фиксирует.
- Клиентские подмодули: скалярное состояние только через `State.x`; API контроллера — `Bind(controller)`. `DefenseState.RaidHooks` / `BaseState.RaidHooks` — мутировать поля, не переприсваивать.
- Ключ `types/baseline.json` содержит путь: при переносе кода сверяй мультимножество сообщений до/после и лишь затем `--update-baseline`.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
