# HANDOFF — состояние работы между агентами

> Перезаписывай этот файл целиком в конце сессии (не дописывай историю — она в git). Держи его в пределах ~40 строк.
> Читают оба агента: Antigravity (правило `00_core_workflow.md`) и Claude Code (подключён в `CLAUDE.md`).

- **Агент:** Claude Code
- **Дата:** 2026-12-17
- **Ветка / коммит сессии (сообщение коммита, который включает этот HANDOFF):** `main` / «refactor(data): split DataService into Data/ submodules (phase 2)»

## Сделано
- `docs/REFACTOR_PLAN.md`, фаза 2: `DataService.luau` 2153 -> 381 строка. Вынесено в `Services/Data/`: `DataState` (константы, шаблон, `PlayerStore`, общие таблицы, `runBeforeUnload`, `deepCloneValue`), `Serialization`, `BaseSerialization`, `Migrations` (таблица модуля — `DataMigrations`), `RaidRegistry`, `ProfileSession` (все < 600).
- Отклонения от плана: сериализация разбита на две части (иначе > 600); добавлены `DataState`, `RaidRegistry`, `ProfileSession` — без них `DataService` оставался ~1100 строк.
- Перенос сделан скриптом по диапазонам строк: каждая строка исходника присутствует в новых файлах (сверка мультимножеством). Изменены только связки: `function DataService.X` -> `function <Module>.X`, вызовы чужих функций -> `<Module>.X`, алиасы `local x = Module.x`, экспорты в конце модулей. `DataService` реэкспортирует перенесённый публичный API (`DataService.X = Module.X`) и тип `LoadProfileOptions`; внешний API не изменился.
- `docs/ARCHITECTURE.md` (раздел DataService) и `docs/CODEBASE_INDEX.md` обновлены.

## В работе
- —

## Следующий шаг
- Фаза 3 (серверные монолиты: `NPCService`, `BuildingValidator`, `BaseService`, `DefenseService`, `LootService`, `VendorService`) — в новой сессии.

## Статус проверки
- `scripts/check.ps1`: stylua OK, selene 0/0, rojo build OK.
- Playtest: Rojo синхронизировал `Services.Data`; сервер и клиент стартуют, в Output нет ошибок require/nil и нет "failed to load". В Edit `require(DataService)` отдаёт все функции API, `MigrateProfileData({})` -> `SchemaVersion=9`. Явного лога о загрузке профиля нет, поэтому она отдельно не подтверждена. Есть warn про ассет `rbxassetid://203785492`, он к рефакторингу не относится.

## Подводные камни
- Порядок `require` в `Data/`: State -> Serialization -> BaseSerialization -> Migrations -> RaidRegistry -> ProfileSession -> DataService. Подмодули не требуют `DataService` (нет циклов).
- Общие изменяемые таблицы живут в `DataState` и используются по ссылке-алиасу — не переприсваивай их (`Profiles = {}`), только мутируй.
- `RegisterRaidableBase`, `AppendDefenseLog`, геттеры/сеттеры полей остались в `DataService` (им нужен `GetData`).
- Порядок `require` в `Raid/`: State -> Defender -> Stash -> Pieces -> Lifecycle -> Remotes/Placement -> RaidService.
- `execute_luau` в Play грузит СВОИ копии модулей (отдельный кэш `require`): состояние реального сервера оттуда не видно.
- `.claude/skills` — junction, не в git; на новой машине: `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup_agent_links.ps1`.
