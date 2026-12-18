--!strict
-- Вынесено из DataService.luau (фаза 2 REFACTOR_PLAN). Тела функций перенесены без изменений.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Config = require(ReplicatedStorage.Shared.Config)
local Recipes = require(ReplicatedStorage.Shared.configs.Recipes)
local Weapons = require(ReplicatedStorage.Shared.configs.Weapons)
local MagazineMath = require(ReplicatedStorage.Shared.MagazineMath)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local DataState = require(ServerScriptService.Server.Services.Data.DataState)

type Slot = Types.Slot
type InventorySlot = Types.InventorySlot
type EquipmentMap = Types.EquipmentMap
type SurvivalStats = Types.SurvivalStats
type DeathGhostPoint = Types.DeathGhostPoint
type DefenseLogEntry = Types.DefenseLogEntry

local MAX_SAVED_DEFENSE_REPORTS = DataState.MAX_SAVED_DEFENSE_REPORTS

local Serialization = {}

-- Slot.Mag: только у магазинного оружия, целое в [0, MaxRounds]; 0 хранится как nil.
local function readMag(id: string, raw: any): number?
	local weapon = Weapons[id]
	if weapon == nil or not MagazineMath.IsMagazineWeapon(weapon) then
		return nil
	end
	local rounds = MagazineMath.SanitizeRounds(raw, weapon)
	return if rounds > 0 then rounds else nil
end

local function deserializeInventory(rawInv: { [any]: any }): Types.Inventory
	local inv: Types.Inventory = {}
	for k, v in rawInv do
		local slotIndex = tonumber(k)
		if
			slotIndex
			and slotIndex >= 1
			and slotIndex <= Types.INVENTORY_SIZE
			and slotIndex % 1 == 0
			and type(v) == "table"
			and type(v.Id) == "string"
			and type(v.Count) == "number"
			and v.Count > 0
		then
			inv[slotIndex] = {
				Id = v.Id,
				Count = math.floor(v.Count),
				Mag = readMag(v.Id, v.Mag),
			}
		end
	end
	return inv
end

local function serializeInventory(inv: Types.Inventory): { [string]: Slot }
	local raw: { [string]: Slot } = {}
	for i = 1, Types.INVENTORY_SIZE do
		local slot = inv[i]
		if slot and slot.Count > 0 then
			raw[tostring(i)] = {
				Id = slot.Id,
				Count = slot.Count,
				Mag = readMag(slot.Id, slot.Mag),
			}
		end
	end
	return raw
end

local function deserializeEquipment(rawEquip: any): EquipmentMap
	local equip: EquipmentMap = {}
	if type(rawEquip) ~= "table" then
		return equip
	end
	for equipKey, v in rawEquip do
		if
			Types.IsValidString(equipKey, 1, 32)
			and type(v) == "table"
			and Types.IsValidString(v.Id, 1, 64)
			and Types.IsFiniteNumber(v.Count)
			and v.Count > 0
		then
			equip[equipKey :: string] = {
				Id = v.Id :: string,
				Count = math.floor(v.Count :: number),
			}
		end
	end
	return equip
end

local function serializeEquipment(equip: EquipmentMap?): { [string]: InventorySlot }
	local raw: { [string]: InventorySlot } = {}
	if type(equip) ~= "table" then
		return raw
	end
	for equipKey, slot in equip do
		if
			Types.IsValidString(equipKey, 1, 32)
			and slot ~= nil
			and Types.IsValidString(slot.Id, 1, 64)
			and Types.IsFiniteNumber(slot.Count)
			and slot.Count > 0
		then
			raw[equipKey] = {
				Id = slot.Id,
				Count = math.floor(slot.Count),
			}
		end
	end
	return raw
end

local function sanitizeStat(value: any, defaultValue: number, minValue: number, maxValue: number): number
	if type(value) == "number" and value == value and math.abs(value) ~= math.huge then
		return math.clamp(value, minValue, maxValue)
	end
	return defaultValue
end

local function isValidFiniteInteger(val: any): boolean
	return type(val) == "number" and val == val and val % 1 == 0 and math.abs(val) ~= math.huge
end

local function deserializeStats(rawStats: any): SurvivalStats
	if type(rawStats) ~= "table" then
		return {
			Health = Types.MAX_HEALTH,
			Hunger = Types.MAX_HUNGER,
			Thirst = Types.MAX_THIRST,
			WellFedEndTime = 0,
			WellFedStaminaMult = 1.0,
		}
	end
	local wellFedEndTime = if isValidFiniteInteger(rawStats.WellFedEndTime)
			and (rawStats.WellFedEndTime :: number) >= 0
		then math.floor(rawStats.WellFedEndTime :: number)
		else 0
	return {
		Health = sanitizeStat(rawStats.Health, Types.MAX_HEALTH, 0, Types.MAX_HEALTH),
		Hunger = sanitizeStat(rawStats.Hunger, Types.MAX_HUNGER, 0, Types.MAX_HUNGER),
		Thirst = sanitizeStat(rawStats.Thirst, Types.MAX_THIRST, 0, Types.MAX_THIRST),
		WellFedEndTime = wellFedEndTime,
		WellFedStaminaMult = sanitizeStat(rawStats.WellFedStaminaMult, 1.0, 1.0, 2.0),
	}
end

local function serializeStats(stats: SurvivalStats): SurvivalStats
	local wellFedEndTime = if isValidFiniteInteger(stats.WellFedEndTime)
			and (stats.WellFedEndTime :: number) >= 0
		then math.floor(stats.WellFedEndTime :: number)
		else 0
	return {
		Health = sanitizeStat(stats.Health, Types.MAX_HEALTH, 0, Types.MAX_HEALTH),
		Hunger = sanitizeStat(stats.Hunger, Types.MAX_HUNGER, 0, Types.MAX_HUNGER),
		Thirst = sanitizeStat(stats.Thirst, Types.MAX_THIRST, 0, Types.MAX_THIRST),
		WellFedEndTime = wellFedEndTime,
		WellFedStaminaMult = sanitizeStat(stats.WellFedStaminaMult, 1.0, 1.0, 2.0),
	}
end

local function deserializeDeathPoints(rawPoints: any): { DeathGhostPoint }
	local points: { DeathGhostPoint } = {}
	if type(rawPoints) ~= "table" then
		return points
	end
	for _, rawPoint in rawPoints do
		if #points >= 12 then
			break
		end
		if
			type(rawPoint) == "table"
			and SecurityService.IsFiniteNumber(rawPoint.PosX)
			and SecurityService.IsFiniteNumber(rawPoint.PosY)
			and SecurityService.IsFiniteNumber(rawPoint.PosZ)
			and type(rawPoint.Cause) == "string"
			and type(rawPoint.RaiderName) == "string"
		then
			table.insert(points, {
				PosX = rawPoint.PosX,
				PosY = rawPoint.PosY,
				PosZ = rawPoint.PosZ,
				Cause = string.sub(rawPoint.Cause, 1, 96),
				RaiderName = string.sub(rawPoint.RaiderName, 1, 48),
			})
		end
	end
	return points
end

local function deserializeDefenseLogs(rawLogs: any): { DefenseLogEntry }
	local logs: { DefenseLogEntry } = {}
	if type(rawLogs) ~= "table" then
		return logs
	end
	for _, rawEntry in rawLogs do
		if type(rawEntry) == "table" and type(rawEntry.RaiderName) == "string" then
			local id = if type(rawEntry.Id) == "string" and #rawEntry.Id > 0
				then string.sub(rawEntry.Id, 1, 64)
				else string.format("log_%d_%d", os.time(), #logs + 1)
			local raiderUserId = if isValidFiniteInteger(rawEntry.RaiderUserId)
				then math.floor(rawEntry.RaiderUserId)
				else 0
			local targetTier = if isValidFiniteInteger(rawEntry.TargetTier)
				then math.clamp(math.floor(rawEntry.TargetTier), 1, 3)
				else 1
			local livesSpent = if isValidFiniteInteger(rawEntry.LivesSpent)
				then math.max(0, math.floor(rawEntry.LivesSpent))
				else 0
			local maxLives = if isValidFiniteInteger(rawEntry.MaxLives)
				then math.max(1, math.floor(rawEntry.MaxLives))
				else Config.Raid.MaxLives
			local rewardScrap = if isValidFiniteInteger(rawEntry.RewardScrap)
				then math.max(0, math.floor(rawEntry.RewardScrap))
				else 0
			local timestamp = if isValidFiniteInteger(rawEntry.Timestamp) and rawEntry.Timestamp >= 0
				then math.floor(rawEntry.Timestamp)
				else os.time()
			local summary = if type(rawEntry.Summary) == "string" then string.sub(rawEntry.Summary, 1, 140) else ""
			table.insert(logs, {
				Id = id,
				RaiderUserId = raiderUserId,
				RaiderName = string.sub(rawEntry.RaiderName, 1, 48),
				TargetTier = targetTier,
				Defended = rawEntry.Defended == true,
				LivesSpent = livesSpent,
				MaxLives = maxLives,
				RewardScrap = rewardScrap,
				Timestamp = timestamp,
				GhostsShown = rawEntry.GhostsShown == true,
				DeathPoints = deserializeDeathPoints(rawEntry.DeathPoints),
				Summary = summary,
			})
		end
	end
	while #logs > MAX_SAVED_DEFENSE_REPORTS do
		table.remove(logs, 1)
	end
	return logs
end

local function serializeDefenseLogs(logs: { DefenseLogEntry }?): { DefenseLogEntry }
	return deserializeDefenseLogs(logs)
end

local function deserializeBlueprints(rawBlueprints: any): { [string]: boolean }
	local unlocked: { [string]: boolean } = {}
	if type(rawBlueprints) ~= "table" then
		return unlocked
	end
	for k, v in rawBlueprints do
		if type(k) == "string" and v == true then
			local recipe = Recipes[k]
			if recipe ~= nil and recipe.RequiresBlueprint then
				unlocked[k] = true
			end
		end
	end
	return unlocked
end

local function serializeBlueprints(unlocked: { [string]: boolean }?): { [string]: boolean }
	return deserializeBlueprints(unlocked)
end

local function isValidMountSurface(val: any): boolean
	return val == "Floor" or val == "Wall" or val == "Ceiling"
end

local function deserializeStorage(rawStorage: any, maxSlots: number): { [string]: Slot }
	local storage: { [string]: Slot } = {}
	if type(rawStorage) ~= "table" then
		return storage
	end

	for k, v in rawStorage do
		local slotIndex = tonumber(k)
		if
			slotIndex ~= nil
			and slotIndex >= 1
			and slotIndex <= maxSlots
			and slotIndex % 1 == 0
			and type(v) == "table"
			and type(v.Id) == "string"
			and #v.Id > 0
			and type(v.Count) == "number"
			and v.Count == v.Count
			and math.abs(v.Count) ~= math.huge
			and v.Count > 0
		then
			storage[tostring(slotIndex)] = {
				Id = v.Id :: string,
				Count = math.floor(v.Count :: number),
			}
		end
	end

	return storage
end

local function serializeStorage(storage: { [string]: Slot }?, maxSlots: number): { [string]: Slot }
	local raw: { [string]: Slot } = {}
	if type(storage) ~= "table" then
		return raw
	end

	for k, v in storage do
		local slotIndex = tonumber(k)
		if
			slotIndex ~= nil
			and slotIndex >= 1
			and slotIndex <= maxSlots
			and slotIndex % 1 == 0
			and type(v) == "table"
			and type(v.Id) == "string"
			and #v.Id > 0
			and type(v.Count) == "number"
			and v.Count > 0
		then
			raw[tostring(slotIndex)] = {
				Id = v.Id,
				Count = math.floor(v.Count),
			}
		end
	end

	return raw
end

Serialization.deserializeBlueprints = deserializeBlueprints
Serialization.deserializeDefenseLogs = deserializeDefenseLogs
Serialization.deserializeEquipment = deserializeEquipment
Serialization.deserializeInventory = deserializeInventory
Serialization.deserializeStats = deserializeStats
Serialization.deserializeStorage = deserializeStorage
Serialization.isValidFiniteInteger = isValidFiniteInteger
Serialization.isValidMountSurface = isValidMountSurface
Serialization.sanitizeStat = sanitizeStat
Serialization.serializeBlueprints = serializeBlueprints
Serialization.serializeDefenseLogs = serializeDefenseLogs
Serialization.serializeEquipment = serializeEquipment
Serialization.serializeInventory = serializeInventory
Serialization.serializeStats = serializeStats
Serialization.serializeStorage = serializeStorage

return Serialization
