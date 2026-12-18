--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Frozen = require(ReplicatedStorage.Shared.Frozen)
local Types = require(ReplicatedStorage.Shared.Types)

export type ExplosiveConfig = Types.ExplosiveConfig

local Explosives: { [string]: ExplosiveConfig } = {
	satchel_charge = Frozen.of({
		StructureDamage = 125,
		PlayerDamage = 85,
		Radius = 14,
		FuseTime = 4.0,
	} :: ExplosiveConfig),
	c4_charge = Frozen.of({
		StructureDamage = 500,
		PlayerDamage = 120,
		Radius = 16,
		FuseTime = 5.0,
	} :: ExplosiveConfig),
}

return table.freeze(Explosives)
