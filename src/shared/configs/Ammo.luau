--!strict
-- Патроны огнестрела: баллистика и урон. Оружие (configs/Weapons) задаёт темп, разброс, отдачу и DamageMultiplier.
-- Расчёт полёта/урона — shared/BulletMath; ожидаемые выстрелы до смерти — docs/BALANCE.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Frozen = require(ReplicatedStorage.Shared.Frozen)
local Types = require(ReplicatedStorage.Shared.Types)

export type AmmoConfig = Types.AmmoConfig

local Ammo: { [string]: AmmoConfig } = {
	pistol_ammo = Frozen.of({
		MuzzleVelocity = 1100,
		GravityScale = 1.0,
		Drag = 0.5,
		Damage = 26,
		HeadMult = 2.5,
		BleedChance = 0.25,
		MaxRange = 350,
		StructureDamage = 32,
	} :: AmmoConfig),
	rifle_ammo = Frozen.of({
		MuzzleVelocity = 2400,
		GravityScale = 1.0,
		Drag = 0.3,
		Damage = 42,
		HeadMult = 2.5,
		BleedChance = 0.4,
		MaxRange = 800,
		StructureDamage = 40,
	} :: AmmoConfig),
	shotgun_shell = Frozen.of({
		MuzzleVelocity = 800,
		GravityScale = 1.0,
		Drag = 2.0,
		Damage = 13,
		HeadMult = 2.0,
		BleedChance = 0.15,
		MaxRange = 120,
		StructureDamage = 6,
		Pellets = 8,
		PelletSpreadDeg = 3.5,
	} :: AmmoConfig),
}

return table.freeze(Ammo)
