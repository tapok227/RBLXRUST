--!strict
-- Ранения игрока по зоне попадания (пули — Combat/Firearms, стрелы — Combat/Ranged):
-- ноги -> замедление (HitZones.LegSlow), грудь/живот -> шанс кровотечения (HitZones.Bleed).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local HitZones = require(ReplicatedStorage.Shared.configs.HitZones)
local BulletMath = require(ReplicatedStorage.Shared.BulletMath)
local SurvivalService = require(ServerScriptService.Server.Services.SurvivalService)

local rng = Random.new()

local Wounds = {}

function Wounds.Apply(targetPlayer: Player, humanoid: Humanoid, zone: Types.HitZone, bleedChance: number)
	if humanoid.Health <= 0 then
		return
	end
	if zone == "Legs" then
		SurvivalService.ApplyWoundSlow(targetPlayer, HitZones.LegSlow.WalkSpeedMultiplier, HitZones.LegSlow.Duration)
	elseif BulletMath.CanBleed(zone) and rng:NextNumber() < bleedChance then
		SurvivalService.ApplyBleeding(targetPlayer, HitZones.Bleed.Duration, HitZones.Bleed.Dps)
	end
end

return Wounds
