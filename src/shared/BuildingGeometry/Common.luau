--!strict
-- Подмодуль BuildingGeometry (публичный API — через Shared.BuildingGeometry).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)

type BuildPieceType = Types.BuildPieceType
type BuildTier = Types.BuildTier
type SavedBuildPiece = Types.SavedBuildPiece

local Common = {}

export type ParallelWallCandidate = { PieceType: BuildPieceType, CFrame: CFrame }
export type OverlapCheckResult = { Allowed: boolean, Reason: string? }

local TRIANGLE_HEIGHT = BuildingConfig.TriangleHeight
local TRIANGLE_INRADIUS = BuildingConfig.TriangleInradius
local GRID_SIZE = BuildingConfig.GridSize
local WALL_HEIGHT = BuildingConfig.WallHeight
local WALL_BODY_HEIGHT = BuildingConfig.WallBodyHeight
local HALF_WALL_BODY_HEIGHT = BuildingConfig.HalfWallBodyHeight
local QUARTER_WALL_HEIGHT = BuildingConfig.QuarterWallHeight
local WALL_THICKNESS = BuildingConfig.WallThickness
local FLOOR_THICKNESS = BuildingConfig.FloorThickness
local FOUNDATION_THICKNESS = BuildingConfig.FoundationThickness
local COS_15_DEG = math.cos(math.rad(15))

local function spawnPrim(
	className: "Part" | "WedgePart",
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	isGhost: boolean
): BasePart
	local part = Instance.new(className) :: BasePart
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CanCollide = not isGhost
	part.CanQuery = not isGhost
	part.CanTouch = not isGhost
	part.CastShadow = not isGhost
	part.Transparency = if isGhost then 0.5 else 0
	if isGhost then
		part.Material = Enum.Material.SmoothPlastic
	end
	part.Parent = parent
	return part
end

function Common.CanonicalPieceType(pieceType: string): BuildPieceType
	return BuildingConfig.NormalizePieceType(pieceType) or (pieceType :: BuildPieceType)
end

function Common.GetWallBodyHeight(pieceType: BuildPieceType): number
	local canonical = Common.CanonicalPieceType(pieceType)
	if canonical == "half_wall" then
		return HALF_WALL_BODY_HEIGHT
	elseif canonical == "quarter_wall" then
		return QUARTER_WALL_HEIGHT
	end
	return WALL_BODY_HEIGHT
end

function Common.IsFullHeightWall(pieceType: BuildPieceType): boolean
	local canonical = Common.CanonicalPieceType(pieceType)
	return canonical == "wall" or canonical == "doorway" or canonical == "window_wall"
end

function Common.ExtractYawDegrees(cf: CFrame): number
	local _, yRad, _ = cf:ToOrientation()
	local deg = math.deg(yRad) % 360
	return if deg < 0 then deg + 360 else deg
end

function Common.QuantizeYaw30(yawDeg: number): number
	local snapped = (math.floor((yawDeg / 30) + 0.5) * 30) % 360
	return if snapped < 0 then snapped + 360 else snapped
end

function Common.ComposeWorldCFrame(posX: number, posY: number, posZ: number, rotYDeg: number): CFrame
	return CFrame.new(posX, posY, posZ) * CFrame.Angles(0, math.rad(rotYDeg), 0)
end

function Common.ConvertLegacyGridPiece(
	pieceType: BuildPieceType,
	gridX: number,
	gridY: number,
	gridZ: number,
	rotY: number
): CFrame
	local canonical = Common.CanonicalPieceType(pieceType)
	local baseCF = CFrame.new(gridX * GRID_SIZE, gridY * WALL_HEIGHT, gridZ * GRID_SIZE)
		* CFrame.Angles(0, math.rad(rotY), 0)
	if canonical == "foundation" or canonical == "triangle_foundation" then
		return baseCF
	elseif canonical == "wall" or canonical == "doorway" or canonical == "window_wall" then
		return baseCF * CFrame.new(0, FOUNDATION_THICKNESS, -GRID_SIZE * 0.5)
	elseif canonical == "roof" or canonical == "triangle_floor" then
		return baseCF * CFrame.new(0, FOUNDATION_THICKNESS + WALL_BODY_HEIGHT, 0)
	end
	return baseCF * CFrame.new(0, FOUNDATION_THICKNESS, 0)
end

function Common.GetPieceWorldCFrame(piece: SavedBuildPiece, originOffset: Vector3?): CFrame
	local offset = originOffset or Vector3.zero
	if typeof(piece.PosX) == "number" and typeof(piece.PosY) == "number" and typeof(piece.PosZ) == "number" then
		return CFrame.new(offset.X + piece.PosX, offset.Y + piece.PosY, offset.Z + piece.PosZ)
			* CFrame.Angles(0, math.rad(piece.RotY), 0)
	end
	return CFrame.new(offset)
		* Common.ConvertLegacyGridPiece(
			piece.PieceType,
			piece.GridX or 0,
			piece.GridY or 0,
			piece.GridZ or 0,
			piece.RotY
		)
end

function Common.ComputeMaxHp(pieceType: BuildPieceType, tier: BuildTier): number
	local pieceConfig = BuildingConfig.Pieces[pieceType]
	local tierConfig = BuildingConfig.Tiers[tier]
	if pieceConfig == nil or tierConfig == nil then
		return 100
	end
	return math.floor(pieceConfig.BaseHp * tierConfig.HpMultiplier + 0.5)
end

Common.TRIANGLE_HEIGHT = TRIANGLE_HEIGHT
Common.TRIANGLE_INRADIUS = TRIANGLE_INRADIUS
Common.GRID_SIZE = GRID_SIZE
Common.WALL_HEIGHT = WALL_HEIGHT
Common.WALL_BODY_HEIGHT = WALL_BODY_HEIGHT
Common.HALF_WALL_BODY_HEIGHT = HALF_WALL_BODY_HEIGHT
Common.QUARTER_WALL_HEIGHT = QUARTER_WALL_HEIGHT
Common.WALL_THICKNESS = WALL_THICKNESS
Common.FLOOR_THICKNESS = FLOOR_THICKNESS
Common.FOUNDATION_THICKNESS = FOUNDATION_THICKNESS
Common.COS_15_DEG = COS_15_DEG
Common.spawnPrim = spawnPrim

return Common
