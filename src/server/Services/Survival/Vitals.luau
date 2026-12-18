--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local Bleeding = require(ServerScriptService.Server.Services.Survival.Bleeding)
local Common = require(ServerScriptService.Server.Services.Survival.Common)

local HUNGER_LOSS_PER_TICK = 0.35
local THIRST_LOSS_PER_TICK = 0.5

local isWellFed = Common.IsWellFed
local isHungerDrainFrozen = Common.IsHungerDrainFrozen
local setAttributeIfChanged = Common.SetAttributeIfChanged
local syncPlayerAttributes = Common.SyncPlayerAttributes
local getAliveCharacterParts = Common.GetAliveCharacterParts

local Vitals = {}

export type VitalsDeps = {
	LastDamageAt: { [Player]: number },
	HpRegenAccum: { [Player]: number },
}

local lastDamageAt: { [Player]: number } = {}
local hpRegenAccum: { [Player]: number } = {}

function Vitals.Bind(deps: VitalsDeps)
	lastDamageAt = deps.LastDamageAt
	hpRegenAccum = deps.HpRegenAccum
end

local function stepSurvivalLoop()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		if DataService.IsTeleporting(player) or SecurityService.IsTeleportLocked(player) then
			continue
		end

		local data = DataService.GetData(player)
		local _, _, humanoid = getAliveCharacterParts(player)
		if data ~= nil and humanoid ~= nil then
			local stats = data.Stats
			if not isHungerDrainFrozen(player) then
				stats.Hunger = math.clamp(stats.Hunger - HUNGER_LOSS_PER_TICK, 0, Types.MAX_HUNGER)
				stats.Thirst = math.clamp(stats.Thirst - THIRST_LOSS_PER_TICK, 0, Types.MAX_THIRST)
			end

			local bleed = Bleeding.Get(player)
			if bleed ~= nil then
				if now >= bleed.ExpiresAt then
					Bleeding.ClearBleeding(player)
				else
					local bleedDamage = bleed.Dps * Types.SURVIVAL_TICK_INTERVAL
					local minHp = if CreativeService.IsCreative(player) then 1 else 0
					humanoid.Health = math.max(minHp, humanoid.Health - bleedDamage)
					lastDamageAt[player] = now
					hpRegenAccum[player] = 0
					setAttributeIfChanged(player, "Bleeding", true)
				end
			end

			if CreativeService.IsCreative(player) and humanoid.Health < 1 then
				humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
				humanoid.Health = 1
			end

			local lastDmg = lastDamageAt[player] or 0
			local canRegenHp = isWellFed(stats)
				and Bleeding.Get(player) == nil
				and (now - lastDmg) >= Config.COMBAT_REGEN_COOLDOWN
				and humanoid.Health > 0
				and humanoid.Health < humanoid.MaxHealth

			if canRegenHp then
				local accum = (hpRegenAccum[player] or 0) + Types.SURVIVAL_TICK_INTERVAL
				while accum >= Config.WELL_FED_HP_INTERVAL and humanoid.Health < humanoid.MaxHealth do
					accum -= Config.WELL_FED_HP_INTERVAL
					humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + Config.WELL_FED_HP_REGEN)
				end
				hpRegenAccum[player] = accum
			else
				hpRegenAccum[player] = 0
			end

			stats.Health = math.clamp(humanoid.Health, 0, humanoid.MaxHealth)
			syncPlayerAttributes(player, stats)
		end
	end
end

Vitals.Step = stepSurvivalLoop

return Vitals
