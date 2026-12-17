--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Common = require(script.Common)
local Sockets = require(script.Sockets)
local Overlap = require(script.Overlap)
local Visuals = require(script.Visuals)
local StructureModels = require(script.StructureModels)
local DeployableModels = require(script.DeployableModels)
local DefenseModels = require(script.DefenseModels)

type BuildPieceType = Types.BuildPieceType
type DefenseMountSurface = Types.DefenseMountSurface

export type ParallelWallCandidate = Common.ParallelWallCandidate
export type OverlapCheckResult = Common.OverlapCheckResult

local BuildingGeometry = {}

BuildingGeometry.CanonicalPieceType = Common.CanonicalPieceType
BuildingGeometry.GetWallBodyHeight = Common.GetWallBodyHeight
BuildingGeometry.IsFullHeightWall = Common.IsFullHeightWall
BuildingGeometry.ExtractYawDegrees = Common.ExtractYawDegrees
BuildingGeometry.QuantizeYaw30 = Common.QuantizeYaw30
BuildingGeometry.ComposeWorldCFrame = Common.ComposeWorldCFrame
BuildingGeometry.ConvertLegacyGridPiece = Common.ConvertLegacyGridPiece
BuildingGeometry.GetPieceWorldCFrame = Common.GetPieceWorldCFrame
BuildingGeometry.ComputeMaxHp = Common.ComputeMaxHp
BuildingGeometry.ApplyTierVisuals = Visuals.ApplyTierVisuals
BuildingGeometry.ApplyWearVisuals = Visuals.ApplyWearVisuals
BuildingGeometry.SetDoorOpen = Visuals.SetDoorOpen
BuildingGeometry.AttachDoorPanel = Visuals.AttachDoorPanel
BuildingGeometry.SetGhostColor = Visuals.SetGhostColor
BuildingGeometry.GetPieceSockets = Sockets.GetPieceSockets
BuildingGeometry.GetSocketById = Sockets.GetSocketById
BuildingGeometry.IsSocketCompatible = Sockets.IsSocketCompatible
BuildingGeometry.GetSocketSlotKey = Sockets.GetSocketSlotKey
BuildingGeometry.ComputeSnappedCFrame = Sockets.ComputeSnappedCFrame
BuildingGeometry.InferRotStepFromCFrame = Sockets.InferRotStepFromCFrame
BuildingGeometry.DoesPieceOccupySocket = Sockets.DoesPieceOccupySocket
BuildingGeometry.GetOverlapBoxes = Overlap.GetOverlapBoxes
BuildingGeometry.CheckParallelWallStacking = Overlap.CheckParallelWallStacking
BuildingGeometry.IsNoBuildInstance = Overlap.IsNoBuildInstance
BuildingGeometry.CheckWorldOverlap = Overlap.CheckWorldOverlap

function BuildingGeometry.CreateModel(
	pieceType: BuildPieceType,
	worldCF: CFrame,
	isGhost: boolean,
	nameOverride: string?,
	mountSurface: DefenseMountSurface?
): Model
	local canonical = Common.CanonicalPieceType(pieceType)
	local model = Instance.new("Model")
	model.Name = nameOverride or canonical

	local primaryPart: BasePart? = nil
	local primaryLocalCF = CFrame.identity

	primaryPart, primaryLocalCF = StructureModels.Build(canonical, model, worldCF, isGhost, mountSurface)
	if primaryPart == nil then
		primaryPart, primaryLocalCF = DeployableModels.Build(canonical, model, worldCF, isGhost, mountSurface)
	end
	if primaryPart == nil then
		primaryPart, primaryLocalCF = DefenseModels.Build(canonical, model, worldCF, isGhost, mountSurface)
	end

	if primaryPart ~= nil then
		model.PrimaryPart = primaryPart
		primaryPart.PivotOffset = primaryLocalCF:Inverse()
	end
	return model
end

BuildingGeometry.CreatePieceModel = BuildingGeometry.CreateModel

return BuildingGeometry
