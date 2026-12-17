--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local ServerScriptService = game:GetService("ServerScriptService")
local ValidatorShared = require(ServerScriptService.Server.Services.Building.ValidatorShared)
local Sockets = require(ServerScriptService.Server.Services.Building.Sockets)
local PlacementChecks = require(ServerScriptService.Server.Services.Building.PlacementChecks)
local TcReach = require(ServerScriptService.Server.Services.Building.TcReach)
local Stability = require(ServerScriptService.Server.Services.Building.Stability)
local DefensePlacement = require(ServerScriptService.Server.Services.Building.DefensePlacement)

export type LivePieceEntry = ValidatorShared.LivePieceEntry
export type PlacementValidationInput = ValidatorShared.PlacementValidationInput
export type CandidatePieceInput = ValidatorShared.CandidatePieceInput
export type PlacementValidationResult = ValidatorShared.PlacementValidationResult

local getBaseFloorGroundY = ValidatorShared.GetBaseFloorGroundY
local findAutoMatchedSocket = Sockets.FindAutoMatchedSocket
local validateDefensePlacement = DefensePlacement.ValidateDefensePlacement

local BuildingValidator = {}
-- Публичный API собран из подмодулей Building/* (вызовы BuildingValidator.X не меняются).
BuildingValidator.ComputeDefenseCapacity = DefensePlacement.ComputeDefenseCapacity
BuildingValidator.QuantizeSocketWorldKey = Sockets.QuantizeSocketWorldKey
BuildingValidator.GetWorldSocketKeyForPiece = Sockets.GetWorldSocketKeyForPiece
BuildingValidator.UnregisterSocketsForPiece = Sockets.UnregisterSocketsForPiece
BuildingValidator.RegisterOccupationsForRecord = Sockets.RegisterOccupationsForRecord
BuildingValidator.HasSupportingWallOnEdges = PlacementChecks.HasSupportingWallOnEdges
BuildingValidator.RaycastFoundationGround = PlacementChecks.RaycastFoundationGround
BuildingValidator.HasDuplicateAtSameSpot = PlacementChecks.HasDuplicateAtSameSpot
BuildingValidator.CheckParallelWallStacking = PlacementChecks.CheckParallelWallStacking
BuildingValidator.CheckWorldOverlap = PlacementChecks.CheckWorldOverlap
BuildingValidator.IsInRaidOutpostZone = PlacementChecks.IsInRaidOutpostZone
BuildingValidator.IsPointInRaidOutpostOrBuffer = PlacementChecks.IsPointInRaidOutpostOrBuffer
BuildingValidator.CheckMaxWallsToTC = TcReach.CheckMaxWallsToTC
BuildingValidator.CanReachToolCupboard = TcReach.CanReachToolCupboard
BuildingValidator.FindUnsupportedPieces = Stability.FindUnsupportedPieces

function BuildingValidator.ValidatePlacement(input: PlacementValidationInput): PlacementValidationResult
	local pieceType = BuildingGeometry.CanonicalPieceType(input.PieceType)
	local pieceConfig = BuildingConfig.Pieces[pieceType]
	if pieceConfig == nil then
		return { Allowed = false, Reason = "Invalid piece type" }
	end

	if pieceConfig.IsDefense == true then
		return validateDefensePlacement(input, pieceType)
	end

	local isRaidMode = input.IsRaidMode == true
	if isRaidMode and pieceType == "tool_cupboard" then
		return { Allowed = false, Reason = "В рейде нельзя устанавливать Tool Cupboard" }
	end

	if not isRaidMode and pieceConfig.MaxPerBase ~= nil then
		local existingCount = 0
		for _, existing in input.BasePieces do
			if BuildingGeometry.CanonicalPieceType(existing.PieceType) == pieceType then
				existingCount += 1
			end
		end
		if existingCount >= pieceConfig.MaxPerBase then
			return {
				Allowed = false,
				Reason = string.format(
					"На базе можно установить не более %d %s",
					pieceConfig.MaxPerBase,
					pieceConfig.Name
				),
			}
		end
	end

	if not isRaidMode and pieceConfig.RequiredBaseTier ~= nil then
		local currentTier = input.PlayerBaseTier or 0
		if currentTier < pieceConfig.RequiredBaseTier then
			return {
				Allowed = false,
				Reason = string.format(
					"Для %s требуется База Tier %d (сейчас Tier %d)",
					pieceConfig.Name,
					pieceConfig.RequiredBaseTier,
					currentTier
				),
			}
		end
	end

	local parentUid = input.ParentUid
	local socketId = input.SocketId
	local authoritativeCF: CFrame
	local resolvedSlotKey: string? = nil

	if parentUid == nil or socketId == nil then
		if pieceConfig.Category ~= "Foundation" and not pieceConfig.AssaultDeployable then
			local matchedParent, matchedSocket, matchedStep, matchedCF =
				findAutoMatchedSocket(pieceType, input.RequestedCFrame, input.PlayerRecords, input.ExplicitRotStep)
			if matchedParent == nil or matchedSocket == nil or matchedCF == nil then
				return { Allowed = false, Reason = "Non-foundation piece requires valid supporting socket" }
			end
			parentUid = matchedParent.Piece.Uid
			socketId = matchedSocket.Id
			input.ExplicitRotStep = matchedStep
		end
	end

	if parentUid ~= nil and socketId ~= nil then
		local anchorRecord = input.AllRecordsByUid[parentUid]
		if anchorRecord == nil or anchorRecord.Owner ~= input.Player or anchorRecord.Model.Parent == nil then
			return { Allowed = false, Reason = "Invalid parent structure" }
		end
		if BuildingGeometry.CanonicalPieceType(anchorRecord.Piece.PieceType) == "quarter_wall" then
			return {
				Allowed = false,
				Reason = "На четверть стены запрещено устанавливать блоки",
			}
		end

		local socket = BuildingGeometry.GetSocketById(anchorRecord.Piece.PieceType, socketId)
		if
			socket == nil or not BuildingGeometry.IsSocketCompatible(anchorRecord.Piece.PieceType, socket, pieceType)
		then
			return { Allowed = false, Reason = "Incompatible socket" }
		end

		local rotStep = BuildingGeometry.InferRotStepFromCFrame(
			anchorRecord.Piece.PieceType,
			anchorRecord.CFrame,
			socket,
			pieceType,
			input.RequestedCFrame,
			input.ExplicitRotStep
		)
		local slotKey = BuildingGeometry.GetSocketSlotKey(socket, pieceType, rotStep)
		local anchorOcc = input.OccupiedSockets[parentUid]
		if anchorOcc ~= nil and anchorOcc[slotKey] ~= nil then
			return { Allowed = false, Reason = "Socket already occupied" }
		end

		if socket.Kind == "Top" then
			if
				not BuildingValidator.HasSupportingWallOnEdges(anchorRecord, input.PlayerRecords, input.OccupiedSockets)
			then
				return { Allowed = false, Reason = "Floor requires supporting wall" }
			end
		end

		authoritativeCF = BuildingGeometry.ComputeSnappedCFrame(
			anchorRecord.Piece.PieceType,
			anchorRecord.CFrame,
			socket,
			pieceType,
			rotStep
		)
		resolvedSlotKey = slotKey

		local groundRefY = getBaseFloorGroundY(input.BasePieces, anchorRecord.CFrame.Position.Y)
		local maxAllowedY = groundRefY + BuildingConfig.MaxBuildHeight * BuildingConfig.WallHeight + 2.0
		if authoritativeCF.Position.Y > maxAllowedY then
			return { Allowed = false, Reason = "Max build height exceeded" }
		end
	else
		local yawDeg = BuildingGeometry.QuantizeYaw30(BuildingGeometry.ExtractYawDegrees(input.RequestedCFrame))
		local groundHit = BuildingValidator.RaycastFoundationGround(input.RequestedCFrame.Position, input.Character)
		if groundHit == nil or groundHit.Normal.Y < 0.65 then
			return { Allowed = false, Reason = "Requires flat ground" }
		end
		if BuildingGeometry.IsNoBuildInstance(groundHit.Instance, isRaidMode) then
			return { Allowed = false, Reason = "Blocked by restricted zone" }
		end

		local snapY = groundHit.Position.Y
		if math.abs(input.RequestedCFrame.Position.Y - snapY) > 6.0 then
			return { Allowed = false, Reason = "Ground height mismatch" }
		end

		authoritativeCF = CFrame.new(input.RequestedCFrame.Position.X, snapY, input.RequestedCFrame.Position.Z)
			* CFrame.Angles(0, math.rad(yawDeg), 0)
	end

	local maxAllowedDistance = BuildingConfig.MaxBuildDistance + Types.PING_DISTANCE_TOLERANCE
	if (input.HrpPosition - authoritativeCF.Position).Magnitude > maxAllowedDistance then
		return { Allowed = false, Reason = "Target out of build range" }
	end

	local worldSocketKey = BuildingValidator.GetWorldSocketKeyForPiece(pieceType, authoritativeCF)
	if input.OccupiedWorldKeys[worldSocketKey] ~= nil then
		return { Allowed = false, Reason = "World socket position already occupied" }
	end

	if BuildingValidator.HasDuplicateAtSameSpot(pieceType, authoritativeCF, input.PlayerRecords) then
		return { Allowed = false, Reason = "Duplicate structure at same spot" }
	end

	local wallOk, wallReason =
		BuildingValidator.CheckParallelWallStacking(pieceType, authoritativeCF, input.AllRecordsByUid)
	if not wallOk then
		return { Allowed = false, Reason = wallReason or "Parallel wall stacking blocked" }
	end

	local inOutpostZone = BuildingValidator.IsInRaidOutpostZone(pieceType, authoritativeCF)
	if isRaidMode then
		if not pieceConfig.AssaultDeployable and not inOutpostZone then
			return {
				Allowed = false,
				Reason = "Вне RaidOutpostZone разрешены только штурмовые лестницы и баррикады",
			}
		end
	else
		if inOutpostZone then
			return {
				Allowed = false,
				Reason = "Строительство в зоне рейд-кибитки (RaidOutpostZone) запрещено",
			}
		end
	end

	local overlap = BuildingValidator.CheckWorldOverlap(pieceType, authoritativeCF, nil, parentUid == nil, isRaidMode)
	if not overlap.Allowed then
		return { Allowed = false, Reason = overlap.Reason or "Overlap blocked" }
	end

	if
		not isRaidMode
		and (
			pieceConfig.Category == "Wall"
			or pieceConfig.Category == "Floor"
			or pieceConfig.Category == "Foundation"
			or pieceType == "tool_cupboard"
		)
	then
		local reachable, reachReason = BuildingValidator.CheckMaxWallsToTC(input.PlayerRecords, input.OccupiedSockets, {
			PieceType = pieceType,
			CFrame = authoritativeCF,
			ParentUid = parentUid,
			SocketId = socketId,
		})
		if not reachable then
			return {
				Allowed = false,
				Reason = reachReason
					or "Превышен лимит защиты шкафа: максимум 2 слоя стен до TC",
			}
		end
	end

	local finalRotY = BuildingGeometry.QuantizeYaw30(BuildingGeometry.ExtractYawDegrees(authoritativeCF))
	return {
		Allowed = true,
		AuthoritativeCFrame = authoritativeCF,
		ResolvedParentUid = parentUid,
		ResolvedSocketId = socketId,
		ResolvedSlotKey = resolvedSlotKey,
		WorldSocketKey = worldSocketKey,
		RotY = finalRotY,
	}
end

function BuildingValidator.Init() end

return BuildingValidator
