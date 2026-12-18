--!strict
-- Greybox-модели оружия (COMBAT_PLAN, Фаза 3): данные, а не логика. Строит клиент `Combat/WeaponModelFactory`,
-- если в `ReplicatedStorage.Assets.Weapons.<Asset>` нет готовой модели.
-- Система координат: начало — рукоять (часть `Handle`), ствол вдоль -Z, верх +Y (как у ракетницы).
-- `Muzzle` — точка вспышки; `AimPoint` — верх мушки: при ADS она встаёт в центр экрана.
-- Cylinder: Size.X — длина, ось поворачивается вдоль Z.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Frozen = require(ReplicatedStorage.Shared.Frozen)

export type PartShape = "Block" | "Cylinder" | "Ball"

export type PartSpec = {
	Name: string,
	Shape: PartShape,
	Size: Vector3,
	Pos: Vector3,
	Color: Color3,
	Material: Enum.Material?,
}

export type WeaponModelSpec = {
	Asset: string, -- имя шаблона в Assets.Weapons
	Parts: { PartSpec }, -- первая часть — Handle
	Muzzle: Vector3,
	AimPoint: Vector3,
}

local METAL = Color3.fromRGB(46, 48, 52)
local POLYMER = Color3.fromRGB(30, 31, 33)
local WOOD = Color3.fromRGB(112, 78, 50)
local PIPE = Color3.fromRGB(96, 92, 84)
local SIGHT = Color3.fromRGB(20, 20, 20)

local function part(
	name: string,
	shape: PartShape,
	size: Vector3,
	pos: Vector3,
	color: Color3,
	material: Enum.Material?
): PartSpec
	return Frozen.of(
		{ Name = name, Shape = shape, Size = size, Pos = pos, Color = color, Material = material } :: PartSpec
	)
end

local function spec(asset: string, parts: { PartSpec }, muzzle: Vector3, aimPoint: Vector3): WeaponModelSpec
	return Frozen.of(
		{ Asset = asset, Parts = Frozen.of(parts), Muzzle = muzzle, AimPoint = aimPoint } :: WeaponModelSpec
	)
end

local WeaponModels: { [string]: WeaponModelSpec } = {
	pipe_pistol = spec("PipePistol", {
		part("Handle", "Block", Vector3.new(0.22, 0.6, 0.3), Vector3.new(0, 0, 0.05), WOOD, Enum.Material.Wood),
		part("Body", "Block", Vector3.new(0.24, 0.3, 0.95), Vector3.new(0, 0.42, -0.25), METAL),
		part("Barrel", "Cylinder", Vector3.new(0.7, 0.15, 0.15), Vector3.new(0, 0.45, -1.05), PIPE),
		part("FrontSight", "Block", Vector3.new(0.05, 0.1, 0.05), Vector3.new(0, 0.62, -0.68), SIGHT),
	}, Vector3.new(0, 0.45, -1.42), Vector3.new(0, 0.67, -0.68)),
	semi_rifle = spec("SemiRifle", {
		part("Handle", "Block", Vector3.new(0.22, 0.55, 0.3), Vector3.new(0, 0, 0.1), WOOD, Enum.Material.Wood),
		part("Body", "Block", Vector3.new(0.26, 0.36, 2.4), Vector3.new(0, 0.38, 0.1), WOOD, Enum.Material.Wood),
		part("Barrel", "Cylinder", Vector3.new(1.8, 0.12, 0.12), Vector3.new(0, 0.45, -2.0), METAL),
		part("Mag", "Block", Vector3.new(0.18, 0.4, 0.3), Vector3.new(0, 0.05, -0.6), METAL),
		part("FrontSight", "Block", Vector3.new(0.05, 0.14, 0.05), Vector3.new(0, 0.58, -2.7), SIGHT),
	}, Vector3.new(0, 0.45, -2.92), Vector3.new(0, 0.65, -2.7)),
	assault_rifle = spec("AssaultRifle", {
		part("Handle", "Block", Vector3.new(0.22, 0.55, 0.3), Vector3.new(0, 0, 0.1), POLYMER),
		part("Body", "Block", Vector3.new(0.28, 0.4, 2.6), Vector3.new(0, 0.42, 0), POLYMER),
		part("Barrel", "Cylinder", Vector3.new(1.1, 0.14, 0.14), Vector3.new(0, 0.48, -1.85), METAL),
		part("Mag", "Block", Vector3.new(0.18, 0.7, 0.32), Vector3.new(0, -0.05, -0.6), METAL),
		part("FrontSight", "Block", Vector3.new(0.05, 0.22, 0.05), Vector3.new(0, 0.72, -1.25), SIGHT),
	}, Vector3.new(0, 0.48, -2.42), Vector3.new(0, 0.83, -1.25)),
	pump_shotgun = spec("PumpShotgun", {
		part("Handle", "Block", Vector3.new(0.22, 0.55, 0.3), Vector3.new(0, 0, 0.1), WOOD, Enum.Material.Wood),
		part("Body", "Block", Vector3.new(0.28, 0.38, 2.2), Vector3.new(0, 0.38, 0.35), METAL),
		part("Barrel", "Cylinder", Vector3.new(1.9, 0.17, 0.17), Vector3.new(0, 0.5, -1.7), METAL),
		part("Pump", "Block", Vector3.new(0.3, 0.24, 0.7), Vector3.new(0, 0.3, -1.35), WOOD, Enum.Material.Wood),
		part(
			"FrontSight",
			"Ball",
			Vector3.new(0.07, 0.07, 0.07),
			Vector3.new(0, 0.6, -2.58),
			Color3.fromRGB(210, 200, 170)
		),
	}, Vector3.new(0, 0.5, -2.66), Vector3.new(0, 0.63, -2.58)),
	hunting_bow = spec("HuntingBow", {
		part("Handle", "Block", Vector3.new(0.16, 0.5, 0.2), Vector3.new(0, 0, 0), WOOD, Enum.Material.Wood),
		part("LimbUpper", "Block", Vector3.new(0.08, 1.05, 0.12), Vector3.new(0, 0.75, 0.15), WOOD, Enum.Material.Wood),
		part(
			"LimbLower",
			"Block",
			Vector3.new(0.08, 1.05, 0.12),
			Vector3.new(0, -0.75, 0.15),
			WOOD,
			Enum.Material.Wood
		),
		part("String", "Block", Vector3.new(0.02, 2.5, 0.02), Vector3.new(0, 0, 0.4), Color3.fromRGB(225, 220, 205)),
		-- AimPoint правее рукояти (полка для стрелы): при ADS лук стоит левее центра, а не поперёк обзора.
	}, Vector3.new(0, 0.12, -0.2), Vector3.new(0.35, 0.3, -0.1)),
}

return table.freeze(WeaponModels)
