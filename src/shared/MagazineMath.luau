--!strict
-- Магазин огнестрела: чистые функции. Патроны лежат в Slot.Mag (сервер); клиент видит только «примерный» уровень.
-- Быстрая перезарядка (в оружии есть патрон) — ёмкость MagSize + 1 (патронник), пустая — MagSize.
-- ReloadPerRound (дробовик): по одному патрону за цикл, ёмкость MagSize.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Shared.configs.Weapons)

type WeaponConfig = Types.WeaponConfig
type Slot = Types.Slot

export type FillLevel = "Full" | "Almost" | "Half" | "Low" | "Empty"

-- Доли MagSize для «примерного» уровня (решение по умолчанию №2 в docs/COMBAT_PLAN.md).
local FILL_ALMOST_RATIO = 0.7
local FILL_HALF_RATIO = 0.35

local MagazineMath = {}

-- Магазинное оружие: огнестрел (AmmoId без ProjectileId) с MagSize > 0.
function MagazineMath.IsMagazineWeapon(weapon: WeaponConfig?): boolean
	return weapon ~= nil
		and weapon.AmmoId ~= nil
		and weapon.ProjectileId == nil
		and weapon.MagSize ~= nil
		and weapon.MagSize > 0
end

local function magSize(weapon: WeaponConfig): number
	return math.max(0, math.floor(weapon.MagSize or 0))
end

-- Наибольшее допустимое число патронов в оружии (с патронником).
function MagazineMath.MaxRounds(weapon: WeaponConfig): number
	if weapon.ReloadPerRound == true then
		return magSize(weapon)
	end
	return magSize(weapon) + 1
end

-- Ёмкость, до которой доходит перезарядка при текущих патронах.
function MagazineMath.Capacity(weapon: WeaponConfig, rounds: number): number
	if weapon.ReloadPerRound == true or rounds <= 0 then
		return magSize(weapon)
	end
	return magSize(weapon) + 1
end

-- Любое значение (в т.ч. из сохранения) -> целое в [0, MaxRounds].
function MagazineMath.SanitizeRounds(value: any, weapon: WeaponConfig): number
	if typeof(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
		return 0
	end
	return math.clamp(math.floor(value), 0, MagazineMath.MaxRounds(weapon))
end

-- Сколько патронов зарядить из `available` и за сколько секунд. load = 0 — перезарядка не нужна/нечем.
function MagazineMath.PlanReload(weapon: WeaponConfig, rounds: number, available: number): (number, number)
	local need = MagazineMath.Capacity(weapon, rounds) - rounds
	local load = math.max(0, math.min(need, math.floor(available)))
	if weapon.ReloadPerRound == true then
		load = math.min(load, 1)
	end
	if load <= 0 then
		return 0, 0
	end
	local duration = if rounds <= 0
		then weapon.ReloadEmptyTime or weapon.ReloadTime or 0
		else weapon.ReloadTime or weapon.ReloadEmptyTime or 0
	return load, math.max(0, duration)
end

function MagazineMath.FillLevel(weapon: WeaponConfig, rounds: number): FillLevel
	local size = magSize(weapon)
	if rounds <= 0 or size <= 0 then
		return "Empty"
	end
	if rounds >= size then
		return "Full"
	end
	local ratio = rounds / size
	if ratio >= FILL_ALMOST_RATIO then
		return "Almost"
	elseif ratio >= FILL_HALF_RATIO then
		return "Half"
	end
	return "Low"
end

-- Патроны, которые надо вернуть в инвентарь, когда слот с оружием исчезает (смерть, сдача в ящик, крафт).
function MagazineMath.UnloadSlot(slot: Slot): (string?, number)
	local weapon = Weapons[slot.Id]
	if weapon == nil or not MagazineMath.IsMagazineWeapon(weapon) then
		return nil, 0
	end
	local rounds = MagazineMath.SanitizeRounds(slot.Mag, weapon)
	return weapon.AmmoId, rounds
end

return table.freeze(MagazineMath)
