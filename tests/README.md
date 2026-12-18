# Юнит-тесты чистой логики (Lune)

- Запуск: `lune run tests/run.luau` (все) или `lune run tests/run.luau BaseSerializer` (фильтр по имени файла). Входит в `scripts/check.ps1` как `[TESTS]`.
- Lune ставится через Rokit (`rokit.toml`); на новой машине — `rokit install`.

## Как устроено
- `tests/lib/harness.luau` строит виртуальный DataModel из `default.project.json`: `game:GetService("ReplicatedStorage").Shared.X`, `script.Parent.Y`, `require(...)` указывают на файлы `src/`. Datatypes (`Vector3`, `CFrame`, `Instance`, `Enum`…) — из `@lune/roblox`; `Workspace` — настоящий Lune-инстанс (атрибуты, `Instance.new` и `Parent` работают).
- Сервисы вне дерева проекта — заглушки: `HttpService` (`GenerateGUID`, JSON), `RunService` (сервер, Studio), `CollectionService` (теги через инстанс), остальные — универсальный `Stub` (любой индекс/вызов возвращает `Stub`).
- Модули, тянущие рантайм (сервисы с игроками, ProfileStore), подменяй: `T.h:mock("ServerScriptService.Server.Services.DataService", T.h.Stub)` **до** первого `require`.
- У каждого файла-спеки свой `Harness` (свой кэш модулей и моков).

## Спека
```lua
--!nocheck
return function(T)
	local M = T.h:require("ReplicatedStorage.Shared.BaseSerializer")
	T.test("что проверяем", function()
		T.eq(actual, expected, "метка")      -- ещё: T.near, T.truthy, T.falsy, T.deepEq
	end)
end
```
- Файл: `tests/<Модуль>.spec.luau`. Ожидаемые значения баланса бери из конфигов (`Config`, `BuildingConfig`), а не числами — тест ловит логику, а не правки баланса.
- `warn` по замыслу кейса: `T.h:silenceWarn(fn, ...)`, число — `T.h.warnCount`.
- Не покрываются: всё, что требует `Players`, физики, `Raycast`/`GetPartBoundsInBox`, сети — это playtest (`rbx-verifier`).
