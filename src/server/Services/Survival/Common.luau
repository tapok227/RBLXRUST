--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local BaseService = require(ServerScriptService.Server.Services.BaseService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)

type SurvivalStats = Types.SurvivalStats

local Common = {}

local function roundStat(val: number): number
	return math.floor(val * 100 + 0.5) / 100
end

local function isWellFed(stats: SurvivalStats): boolean
	local endTime = stats.WellFedEndTime or 0
	return endTime > os.time()
end

local function getPlayerMaxStamina(player: Player): number
	local data = DataService.GetData(player)
	if data ~= nil and isWellFed(data.Stats) then
		local mult = data.Stats.WellFedStaminaMult or 1.0
		return math.floor(Config.MAX_STAMINA * math.max(1.0, mult) + 0.5)
	end
	return Config.MAX_STAMINA
end

local function isHungerDrainFrozen(player: Player): boolean
	return BaseService.IsBaseMode() and player:GetAttribute("InRaid") ~= true
end

local function setAttributeIfChanged(player: Player, name: string, value: any)
	if player:GetAttribute(name) ~= value then
		player:SetAttribute(name, value)
	end
end

local function syncPlayerAttributes(player: Player, stats: SurvivalStats)
	local endTime = stats.WellFedEndTime or 0
	local nowUnix = os.time()
	local wellFedActive = endTime > nowUnix
	local remaining = if wellFedActive then (endTime - nowUnix) else 0
	if not wellFedActive and (stats.WellFedStaminaMult or 1.0) > 1.0 then
		stats.WellFedStaminaMult = 1.0
	end
	setAttributeIfChanged(player, "Hunger", roundStat(stats.Hunger))
	setAttributeIfChanged(player, "Thirst", roundStat(stats.Thirst))
	setAttributeIfChanged(player, "Starving", stats.Hunger <= 0)
	setAttributeIfChanged(player, "Dehydrated", stats.Thirst <= 0)
	setAttributeIfChanged(player, "WellFed", wellFedActive)
	setAttributeIfChanged(player, "WellFedRemaining", remaining)
	setAttributeIfChanged(player, "MaxStamina", getPlayerMaxStamina(player))
end

local function getAliveCharacterParts(player: Player): (Model?, BasePart?, Humanoid?)
	return SecurityService.GetAliveCharacterRoot(player)
end

Common.IsWellFed = isWellFed
Common.GetPlayerMaxStamina = getPlayerMaxStamina
Common.IsHungerDrainFrozen = isHungerDrainFrozen
Common.SetAttributeIfChanged = setAttributeIfChanged
Common.SyncPlayerAttributes = syncPlayerAttributes
Common.GetAliveCharacterParts = getAliveCharacterParts

return Common
