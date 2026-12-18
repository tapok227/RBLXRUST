# Плейсы и полигон

| Плейс | ID | Как код его определяет |
|---|---|---|
| MainMap (Tier1–3) | `115796771630565` | `Config.Places.MainMap*`; всё, что не `PlayerBase` и не `RaidServerMode` |
| PlayerBase | `133157812100009` | `game.PlaceId == Config.Places.PlayerBase` (`BaseService.IsBaseMode`, `BasePlaceBootstrap.IsBasePlace`) |
| Рейд | тот же MainMap | атрибут `Workspace.RaidServerMode = true` (резервный сервер) |

## Плейс базы
- Один код на все плейсы: тот же `default.project.json`, Rojo подключается к любому открытому плейсу.
- Открыть: Studio -> File -> Open from Roblox -> плейс `133157812100009` (или `Game Explorer`); `rojo serve`, плагин Rojo -> Connect.
- `World/BasePlaceBootstrap` при старте достраивает только недостающее: `BaseGround` (плита 400x400, если под `BaseOrigin` нет земли), `BasePlotBoundary` (жёлтая граница 200x200, без коллизии), `SpawnLocation`, базовый свет. Ничего не удаляет.
- Локальная проверка в обычном (не-базовом) плейсе: задать `Workspace` атрибут `DevPlace = "PlayerBase"` -> включается `ForceBaseMode` и достройка; полигон при этом не строится.
- Публикация: File -> Publish to Roblox (в плейс базы) после проверки; `Config.Places` не менять.

## Боевой полигон
- Строится в Studio автоматически (и на живом сервере при `Config.DevTools.TestRange = true`) в `Config.DevTools.TestRangeOrigin` (4000, 200, 4000); если `Workspace.TestRange` уже есть — пропускается.
- В Studio игрока переносит на площадку при входе (`DevTools.SpawnAtTestRange`); синяя площадка — спавн, зелёная — возврат на обычный спавн, коричневая стойка — ProximityPrompt «всё дальнобойное оружие + по 120 патронов».
- Выключить: `SpawnAtTestRange = false` (не переносить в Studio); на живом сервере полигон по умолчанию выключен (`TestRange = false`).
- Манекены (`Dummy_15/40/80/150`, `Dummy_Moving_50`, `Dummy_Cover_108`) возрождаются через 3 с; табло показывает последнее попадание (цель, зона, урон, дистанция, время).
- `ServerStorage.DevHook` (BindableFunction, только Studio или `DevTools.Enabled`): `:Invoke("give"|"loadout"|"bleed"|"damage"|"teleport"|"shoot"|"lastHit", {userId, ...})` (`shoot`: `{userId, weaponId, dummyName, partName?, aimOffsetY?}`, `lastHit` — зона, урон, дистанция, `FlightTime`, `Drop`) -> `{ok, result/err}`; работает с ЖИВЫМИ сервисами из `execute_luau`.
