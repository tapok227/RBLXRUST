--!strict
-- Общие типы, константы и мелкие хелперы валидатора строительства.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)

type BuildPieceType = Types.BuildPieceType
type BuildSocketDef = Types.BuildSocketDef
type SavedBuildPiece = Types.SavedBuildPiece
type DefenseMountSurface = Types.DefenseMountSurface

export type LivePieceEntry = {
	Owner: Player,
	Piece: SavedBuildPiece,
	Model: Model,
	CFrame: CFrame,
}

export type PlacementValidationInput = {
	Player: Player,
	Character: Model?,
	HrpPosition: Vector3,
	PieceType: BuildPieceType,
	RequestedCFrame: CFrame,
	ParentUid: string?,
	SocketId: string?,
	ExplicitRotStep: number?,
	MountSurface: DefenseMountSurface?,
	PlayerRecords: { [string]: LivePieceEntry },
	AllRecordsByUid: { [string]: LivePieceEntry },
	OccupiedSockets: { [string]: { [string]: string } },
	OccupiedWorldKeys: { [string]: string },
	BasePieces: { SavedBuildPiece },
	PlayerBaseTier: number?,
	IsRaidMode: boolean?,
}

export type CandidatePieceInput = {
	PieceType: BuildPieceType,
	CFrame: CFrame,
	ParentUid: string?,
	SocketId: string?,
}

export type PlacementValidationResult = {
	Allowed: boolean,
	Reason: string?,
	AuthoritativeCFrame: CFrame?,
	ResolvedParentUid: string?,
	ResolvedSocketId: string?,
	ResolvedSlotKey: string?,
	ResolvedMountSurface: DefenseMountSurface?,
	WorldSocketKey: string?,
	RotY: number?,
}

local SOCKET_MATCH_EPSILON = 0.55
local DEFENSE_MIN_SPACING = 2.0

local function getBaseFloorGroundY(pieces: { SavedBuildPiece }, fallbackY: number): number
	local minFoundationY: number? = nil
	for _, piece in pieces do
		local cfg = BuildingConfig.Pieces[piece.PieceType]
		if cfg ~= nil and cfg.Category == "Foundation" then
			local pos = BuildingGeometry.GetPieceWorldCFrame(piece).Position
			if minFoundationY == nil or pos.Y < minFoundationY then
				minFoundationY = pos.Y
			end
		end
	end
	return minFoundationY or fallbackY
end

local function isSurfaceCategory(category: Types.BuildPieceCategory): boolean
	return category == "Foundation" or category == "Floor"
end

local function getSurfaceWallYOffset(category: Types.BuildPieceCategory): number
	return if category == "Foundation" then BuildingConfig.FoundationThickness else BuildingConfig.FloorThickness
end

local ValidatorShared = {}

ValidatorShared.SOCKET_MATCH_EPSILON = SOCKET_MATCH_EPSILON
ValidatorShared.DEFENSE_MIN_SPACING = DEFENSE_MIN_SPACING
ValidatorShared.GetBaseFloorGroundY = getBaseFloorGroundY
ValidatorShared.IsSurfaceCategory = isSurfaceCategory
ValidatorShared.GetSurfaceWallYOffset = getSurfaceWallYOffset

return ValidatorShared
