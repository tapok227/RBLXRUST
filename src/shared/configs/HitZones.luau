--!strict
-- Зоны попадания (одно HP + множители, см. docs/COMBAT_PLAN.md) и эффекты ранений.
-- Голова: HeadMult патрона/оружия, иначе DefaultHeadMult. Какие части тела к какой зоне — Ballistics.ClassifyHitZone.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Frozen = require(ReplicatedStorage.Shared.Frozen)
local Types = require(ReplicatedStorage.Shared.Types)

export type HitZonesConfig = {
	Multipliers: { [Types.HitZone]: number },
	DefaultHeadMult: number,
	-- Пуля теряет урон вместе со скоростью: урон * clamp(v / v0, MinVelocityDamageScale, 1).
	MinVelocityDamageScale: number,
	LegSlow: { WalkSpeedMultiplier: number, Duration: number },
	Bleed: { Duration: number, Dps: number },
}

local HitZones: HitZonesConfig = Frozen.of({
	Multipliers = table.freeze({
		Head = 2.0,
		Thorax = 1.0,
		Stomach = 0.9,
		Arms = 0.6,
		Legs = 0.65,
	}),
	DefaultHeadMult = 2.0,
	MinVelocityDamageScale = 0.5,
	LegSlow = table.freeze({ WalkSpeedMultiplier = 0.7, Duration = 3 }),
	Bleed = table.freeze({ Duration = 10, Dps = 1.5 }),
} :: HitZonesConfig)

return HitZones
