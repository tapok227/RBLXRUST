--!strict
-- Подмодуль BuildingGeometry (публичный API — через Shared.BuildingGeometry).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Common = require(script.Parent.Common)

type BuildPieceType = Types.BuildPieceType
type DefenseMountSurface = Types.DefenseMountSurface

local TRIANGLE_HEIGHT = Common.TRIANGLE_HEIGHT
local GRID_SIZE = Common.GRID_SIZE
local WALL_HEIGHT = Common.WALL_HEIGHT
local WALL_BODY_HEIGHT = Common.WALL_BODY_HEIGHT
local HALF_WALL_BODY_HEIGHT = Common.HALF_WALL_BODY_HEIGHT
local QUARTER_WALL_HEIGHT = Common.QUARTER_WALL_HEIGHT
local WALL_THICKNESS = Common.WALL_THICKNESS
local FLOOR_THICKNESS = Common.FLOOR_THICKNESS
local FOUNDATION_THICKNESS = Common.FOUNDATION_THICKNESS
local spawnPrim = Common.spawnPrim

local StructureModels = {}

-- Ветки бывшего BuildingGeometry.CreateModel; nil, если тип не из этой группы.
function StructureModels.Build(
	canonical: BuildPieceType,
	model: Model,
	worldCF: CFrame,
	isGhost: boolean,
	_mountSurface: DefenseMountSurface?
): (BasePart?, CFrame)
	local primaryPart: BasePart? = nil
	local primaryLocalCF = CFrame.identity

	if canonical == "foundation" or canonical == "roof" then
		local t = if canonical == "foundation" then FOUNDATION_THICKNESS else FLOOR_THICKNESS
		primaryLocalCF = CFrame.new(0, t * 0.5, 0)
		primaryPart =
			spawnPrim("Part", model, "Base", Vector3.new(GRID_SIZE, t, GRID_SIZE), worldCF * primaryLocalCF, isGhost)
	elseif canonical == "triangle_foundation" or canonical == "triangle_floor" then
		local t = if canonical == "triangle_foundation" then FOUNDATION_THICKNESS else FLOOR_THICKNESS
		local zCenter = TRIANGLE_HEIGHT / 6
		local wSize = Vector3.new(t, GRID_SIZE * 0.5, TRIANGLE_HEIGHT)
		primaryLocalCF = CFrame.new(-GRID_SIZE * 0.25, t * 0.5, zCenter)
			* CFrame.Angles(0, math.rad(180), math.rad(-90))
		primaryPart = spawnPrim("WedgePart", model, "LeftWedge", wSize, worldCF * primaryLocalCF, isGhost)
		local rightCF = CFrame.new(GRID_SIZE * 0.25, t * 0.5, zCenter) * CFrame.Angles(0, math.rad(180), math.rad(90))
		spawnPrim("WedgePart", model, "RightWedge", wSize, worldCF * rightCF, isGhost)
	elseif canonical == "wall" then
		primaryLocalCF = CFrame.new(0, WALL_BODY_HEIGHT * 0.5, 0)
		primaryPart = spawnPrim(
			"Part",
			model,
			"Wall",
			Vector3.new(GRID_SIZE, WALL_BODY_HEIGHT, WALL_THICKNESS),
			worldCF * primaryLocalCF,
			isGhost
		)
	elseif canonical == "half_wall" then
		primaryLocalCF = CFrame.new(0, HALF_WALL_BODY_HEIGHT * 0.5, 0)
		primaryPart = spawnPrim(
			"Part",
			model,
			"Wall",
			Vector3.new(GRID_SIZE, HALF_WALL_BODY_HEIGHT, WALL_THICKNESS),
			worldCF * primaryLocalCF,
			isGhost
		)
	elseif canonical == "quarter_wall" then
		primaryLocalCF = CFrame.new(0, QUARTER_WALL_HEIGHT * 0.5, 0)
		primaryPart = spawnPrim(
			"Part",
			model,
			"Wall",
			Vector3.new(GRID_SIZE, QUARTER_WALL_HEIGHT, WALL_THICKNESS),
			worldCF * primaryLocalCF,
			isGhost
		)
	elseif canonical == "sloped_roof" then
		primaryLocalCF = CFrame.new(0, WALL_HEIGHT * 0.5, 0)
		primaryPart = spawnPrim(
			"WedgePart",
			model,
			"RoofWedge",
			Vector3.new(GRID_SIZE, WALL_HEIGHT, GRID_SIZE),
			worldCF * primaryLocalCF,
			isGhost
		)
		spawnPrim(
			"Part",
			model,
			"EaveFascia",
			Vector3.new(GRID_SIZE, FLOOR_THICKNESS, 0.8),
			worldCF * CFrame.new(0, FLOOR_THICKNESS * 0.5, -GRID_SIZE * 0.5 + 0.4),
			isGhost
		)
		spawnPrim(
			"Part",
			model,
			"RidgeCap",
			Vector3.new(GRID_SIZE, 0.4, 0.8),
			worldCF * CFrame.new(0, WALL_HEIGHT - 0.2, GRID_SIZE * 0.5 - 0.4),
			isGhost
		)
	elseif canonical == "doorway" then
		local pSize = Vector3.new(3.5, WALL_BODY_HEIGHT, WALL_THICKNESS)
		spawnPrim("Part", model, "LeftPillar", pSize, worldCF * CFrame.new(-4.25, WALL_BODY_HEIGHT * 0.5, 0), isGhost)
		spawnPrim("Part", model, "RightPillar", pSize, worldCF * CFrame.new(4.25, WALL_BODY_HEIGHT * 0.5, 0), isGhost)
		primaryLocalCF = CFrame.new(0, 8.4, 0)
		primaryPart = spawnPrim(
			"Part",
			model,
			"TopLintel",
			Vector3.new(5.0, 1.6, WALL_THICKNESS),
			worldCF * primaryLocalCF,
			isGhost
		)
	elseif canonical == "window_wall" then
		local pSize = Vector3.new(3.5, WALL_BODY_HEIGHT, WALL_THICKNESS)
		spawnPrim("Part", model, "LeftPillar", pSize, worldCF * CFrame.new(-4.25, WALL_BODY_HEIGHT * 0.5, 0), isGhost)
		spawnPrim("Part", model, "RightPillar", pSize, worldCF * CFrame.new(4.25, WALL_BODY_HEIGHT * 0.5, 0), isGhost)
		primaryLocalCF = CFrame.new(0, 1.3, 0)
		primaryPart = spawnPrim(
			"Part",
			model,
			"BottomSill",
			Vector3.new(5.0, 2.6, WALL_THICKNESS),
			worldCF * primaryLocalCF,
			isGhost
		)
		spawnPrim(
			"Part",
			model,
			"TopHeader",
			Vector3.new(5.0, 2.4, WALL_THICKNESS),
			worldCF * CFrame.new(0, 8.0, 0),
			isGhost
		)
	elseif canonical == "square_stairs" then
		primaryLocalCF = CFrame.new(-3.0, 4.6, -3.0)
		primaryPart =
			spawnPrim("Part", model, "MidLanding", Vector3.new(5.4, 0.8, 5.4), worldCF * primaryLocalCF, isGhost)
		spawnPrim(
			"WedgePart",
			model,
			"LowerRamp",
			Vector3.new(5.4, 5.0, 5.8),
			worldCF * CFrame.new(-3.0, 2.5, 2.6) * CFrame.Angles(0, math.rad(180), 0),
			isGhost
		)
		spawnPrim(
			"WedgePart",
			model,
			"UpperRamp",
			Vector3.new(5.4, 5.0, 6.3),
			worldCF * CFrame.new(2.85, 7.5, -3.0) * CFrame.Angles(0, math.rad(90), 0),
			isGhost
		)
		spawnPrim(
			"Part",
			model,
			"SupportPostA",
			Vector3.new(0.6, 4.2, 0.6),
			worldCF * CFrame.new(-5.3, 2.1, -5.3),
			isGhost
		)
		spawnPrim(
			"Part",
			model,
			"SupportPostB",
			Vector3.new(0.6, 4.2, 0.6),
			worldCF * CFrame.new(-0.7, 2.1, -5.3),
			isGhost
		)
	elseif canonical == "triangle_stairs" then
		primaryLocalCF = CFrame.new(2.3, 4.6, -1.65)
		primaryPart =
			spawnPrim("Part", model, "MidLanding", Vector3.new(2.4, 0.8, 2.6), worldCF * primaryLocalCF, isGhost)
		spawnPrim(
			"WedgePart",
			model,
			"LowerRamp",
			Vector3.new(2.6, 5.0, 4.6),
			worldCF * CFrame.new(-1.1, 2.5, -1.65) * CFrame.Angles(0, math.rad(90), 0),
			isGhost
		)
		local dir2 = Vector3.new(-0.5, 0, math.sqrt(3) / 2)
		local upperCenter = Vector3.new(1.0, 7.5, 1.1)
		spawnPrim(
			"WedgePart",
			model,
			"UpperRamp",
			Vector3.new(2.4, 5.0, 4.6),
			worldCF * CFrame.lookAt(upperCenter, upperCenter - dir2),
			isGhost
		)
		spawnPrim("Part", model, "TopExitPad", Vector3.new(3.6, 0.8, 2.2), worldCF * CFrame.new(0, 9.6, 2.8), isGhost)
		spawnPrim(
			"Part",
			model,
			"SupportPost",
			Vector3.new(0.6, 4.2, 0.6),
			worldCF * CFrame.new(2.3, 2.1, -1.65),
			isGhost
		)
	end
	return primaryPart, primaryLocalCF
end

return StructureModels
