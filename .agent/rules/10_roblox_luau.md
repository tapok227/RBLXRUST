---
description: Стандарты кода Roblox Luau + Rojo — типизация, архитектура сервисов, безопасность клиент-сервер, данные игрока
globs: "**/*.luau"
---

# Язык и типизация
- Только современный **Luau**: `.luau`, `.server.luau`, `.client.luau`. Каждый файл начинается с `--!strict`.
- Строгая типизация аргументов, возвратов и кастомных типов (`export type PlayerData = { ... }`); общие типы — в `src/shared/Types.luau`.
- Никаких `wait()`, `spawn()`, `delay()` — только `task.wait()`, `task.spawn()`, `task.delay()`.
- **Не использовать string interpolation** (`` `...` ``) — только `string.format(...)`, иначе `selene` падает при парсинге.

# Архитектура и Rojo
- Rojo (`default.project.json`): `src/server` -> `ServerScriptService.Server`, `src/client` -> `StarterPlayer.StarterPlayerScripts.Client`, `src/shared` -> `ReplicatedStorage.Shared`.
- Весь код только в `src/`. Скрипты в Studio через MCP не править — Rojo их перезапишет.
- Единые точки входа: `src/server/init.server.luau` (вызывает `Init()` у `Services/*`, приоритетные — `PRIORITY_SERVICES`) и `src/client/init.client.luau` (`Controllers/*`). Новых `Script`/`LocalScript` не плодить.
- Сервисы: `src/server/Services/<Name>.luau` (таблица с `Init()`); контроллеры: `src/client/Controllers/<Name>.luau`.
- Контент (предметы, рецепты, лут, NPC, оружие) — данными в `src/shared/configs/`, не в логике.
- Не создавать циклов `require`.
- **Размер модулей `< 600` строк.** Новую механику не дописывай в конец крупных сервисов: выноси в `src/server/Services/<Domain>/<Feature>.luau` (как `Base/`, `Raid/`), зависимости передавай таблицей `deps`.

# Безопасность (сервер авторитетен)
- Урон, инвентарь, крафт, строительство, валюта, дистанции и сохранение — только на сервере. Клиент шлёт намерения, а не результаты; клиент отвечает за UI, анимации, звуки, VFX.
- Имена Remote-событий — только в `src/shared/Net.luau`.
- Любой аргумент `OnServerEvent`: проверка `typeof`, диапазона, `NaN`/бесконечности (`x ~= x`, `math.abs(x) == math.huge`).

# Данные игрока
- ProfileStore (`src/server/Vendor/ProfileStore.luau`, не править).
- При изменении структуры `PlayerData` подними `Types.CURRENT_DATA_VERSION` и добавь шаг миграции `vN -> v(N+1)` в `DataService.MigrateProfileData` с обратной совместимостью.

# Мир и ассеты
- Объекты мира — Greybox (1–3 примитива на модель, без тяжёлых мешей).
- Фиксированный реестр звуков (`rbxasset://sounds/impact_explosion_03.mp3`, `rbxasset://sounds/action_falling.ogg`) и путей ассетов (`ReplicatedStorage.Assets.Weapons.*`, `ReplicatedStorage.Assets.Projectiles.*`) — без сканирования папок и дерева Studio.
