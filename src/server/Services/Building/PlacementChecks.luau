--!strict
-- Геометрические проверки размещения: опоры, грунт, дубликаты, перекрытия, зона аванпоста рейда.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local ValidatorShared = require(ServerScriptService.Server.Services.Building.ValidatorShared)

type BuildPieceType = Types.BuildPieceType
type DefenseMountSurface = Types.DefenseMountSurface
type LivePieceEntry = ValidatorShared.LivePieceEntry

local SOCKET_MATCH_EPSILON = ValidatorShared.SOCKET_MATCH_EPSILON

local PlacementChecks = {}

function PlacementChecks.HasSupportingWallOnEdges(
	anchorEntry: LivePieceEntry,
	playerRecords: { [string]: LivePieceEntry },
	occupiedSockets: { [string]: { [string]: string } }
): boolean
	local sockets = BuildingGeometry.GetPieceSockets(anchorEntry.Piece.PieceType)
	local occMap = occupiedSockets[anchorEntry.Piece.Uid]
	local anchorCfg = BuildingConfig.Pieces[anchorEntry.Piece.PieceType]
	local wallYOffset = if anchorCfg ~= nil and anchorCfg.Category == "Foundation"
		then BuildingConfig.FoundationThickness
		else BuildingConfig.FloorThickness

	for _, socket in sockets do
		if socket.Kind == "Edge" then
			local wallSlotKey = socket.Id .. ":Wall"
			if occMap ~= nil and occMap[wallSlotKey] ~= nil then
				local occupant = playerRecords[occMap[wallSlotKey]]
				if occupant ~= nil and BuildingGeometry.IsFullHeightWall(occupant.Piece.PieceType) then
					return true
				end
			end
			local edgeWallPos = (anchorEntry.CFrame * socket.LocalCFrame * CFrame.new(0, wallYOffset, 0)).Position
			for _, otherEntry in playerRecords do
				if BuildingGeometry.IsFullHeightWall(otherEntry.Piece.PieceType) then
					if (otherEntry.CFrame.Position - edgeWallPos).Magnitude <= SOCKET_MATCH_EPSILON then
						return true
					end
				end
			end
		end
	end
	return false
end

function PlacementChecks.RaycastFoundationGround(pos: Vector3, playerCharacter: Model?): RaycastResult?
	local excludeList: { Instance } = {}
	if playerCharacter ~= nil then
		table.insert(excludeList, playerCharacter)
	end
	for _, folderName in
		{
			"PlayerBaseStructures",
			"RaidTargetStructures",
			"RaidOutpostStructures",
			"RaidOutpostZone",
			"ResourceNodes",
			"LootContainers",
		}
	do
		local folder = Workspace:FindFirstChild(folderName)
		if folder ~= nil then
			table.insert(excludeList, folder)
		end
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeList

	local origin = Vector3.new(pos.X, pos.Y + 4.0, pos.Z)
	return Workspace:Raycast(origin, Vector3.new(0, -10.0, 0), params)
end

local function isSameHorizontalSpot(a: Vector3, b: Vector3, maxXZ: number, maxY: number): boolean
	local dx = a.X - b.X
	local dz = a.Z - b.Z
	local dy = math.abs(a.Y - b.Y)
	return (dx * dx + dz * dz) <= (maxXZ * maxXZ) and dy <= maxY
end

function PlacementChecks.HasDuplicateAtSameSpot(
	pieceType: BuildPieceType,
	targetCF: CFrame,
	playerRecords: { [string]: LivePieceEntry }
): boolean
	local cfg = BuildingConfig.Pieces[pieceType]
	if cfg == nil then
		return true
	end

	local targetPos = targetCF.Position
	for _, other in playerRecords do
		local otherCfg = BuildingConfig.Pieces[other.Piece.PieceType]
		if otherCfg ~= nil then
			local otherPos = other.CFrame.Position
			if
				(cfg.Category == "Foundation" or cfg.Category == "Floor")
				and (otherCfg.Category == "Foundation" or otherCfg.Category == "Floor")
			then
				if isSameHorizontalSpot(targetPos, otherPos, 4.0, 1.5) then
					return true
				end
			elseif cfg.Category == "Wall" and otherCfg.Category == "Wall" then
				if isSameHorizontalSpot(targetPos, otherPos, 0.6, 0.6) then
					return true
				end
			elseif cfg.Category == "Stairs" and otherCfg.Category == "Stairs" then
				if isSameHorizontalSpot(targetPos, otherPos, 3.0, 4.0) then
					return true
				end
			elseif
				(cfg.Category == "Deployable" or cfg.Category == "Stairs")
				and (otherCfg.Category == "Deployable" or otherCfg.Category == "Stairs")
			then
				if isSameHorizontalSpot(targetPos, otherPos, 2.0, 2.5) then
					return true
				end
			end
		end
	end
	return false
end

function PlacementChecks.CheckParallelWallStacking(
	targetType: BuildPieceType,
	targetCF: CFrame,
	allRecordsByUid: { [string]: LivePieceEntry }
): (boolean, string?)
	local list: { BuildingGeometry.ParallelWallCandidate } = {}
	for _, record in allRecordsByUid do
		if record.Model.Parent ~= nil then
			table.insert(list, {
				PieceType = record.Piece.PieceType,
				CFrame = record.CFrame,
			})
		end
	end
	return BuildingGeometry.CheckParallelWallStacking(targetType, targetCF, list)
end

function PlacementChecks.CheckWorldOverlap(
	pieceType: BuildPieceType,
	targetCF: CFrame,
	excludeInstances: { Instance }?,
	isDetachedFoundation: boolean,
	allowRaidOutpostZone: boolean?,
	mountSurface: DefenseMountSurface?
): BuildingGeometry.OverlapCheckResult
	return BuildingGeometry.CheckWorldOverlap(
		pieceType,
		targetCF,
		excludeInstances,
		isDetachedFoundation,
		allowRaidOutpostZone,
		mountSurface
	)
end

local function collectRaidOutpostParts(): { BasePart }
	local parts: { BasePart } = {}
	local seen: { [BasePart]: boolean } = {}

	local function addFromInstance(inst: Instance?)
		if inst == nil then
			return
		end
		if inst:IsA("BasePart") then
			if not seen[inst] then
				seen[inst] = true
				table.insert(parts, inst)
			end
		else
			for _, desc in inst:GetDescendants() do
				if desc:IsA("BasePart") and not seen[desc] then
					seen[desc] = true
					table.insert(parts, desc)
				end
			end
		end
	end

	addFromInstance(Workspace:FindFirstChild("RaidOutpostZone"))
	for _, tagged in CollectionService:GetTagged("RaidOutpostZone") do
		addFromInstance(tagged)
	end
	return parts
end

function PlacementChecks.IsInRaidOutpostZone(pieceType: BuildPieceType, targetCF: CFrame): boolean
	local zoneParts = collectRaidOutpostParts()
	if #zoneParts == 0 then
		return false
	end

	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = zoneParts :: any

	for _, box in BuildingGeometry.GetOverlapBoxes(pieceType, targetCF, 0.25) do
		local hits = Workspace:GetPartBoundsInBox(box.CFrame, box.Size, params)
		if #hits > 0 then
			return true
		end
	end
	return false
end

function PlacementChecks.IsPointInRaidOutpostOrBuffer(
	pos: Vector3,
	bufferMargin: number?,
	outpostOrigin: Vector3?
): boolean
	local margin = if type(bufferMargin) == "number" and bufferMargin >= 0
		then bufferMargin
		else Config.Raid.OutpostGhostBufferMargin
	local zoneParts = collectRaidOutpostParts()
	for _, part in zoneParts do
		local localPos = part.CFrame:PointToObjectSpace(pos)
		local halfX = part.Size.X * 0.5 + margin
		local halfY = part.Size.Y * 0.5 + margin + 12
		local halfZ = part.Size.Z * 0.5 + margin
		if math.abs(localPos.X) <= halfX and math.abs(localPos.Z) <= halfZ and math.abs(localPos.Y) <= halfY then
			return true
		end
	end

	if outpostOrigin ~= nil then
		local radius = Config.Raid.OutpostRadius + margin
		local dx = pos.X - outpostOrigin.X
		local dz = pos.Z - outpostOrigin.Z
		if math.abs(dx) <= radius and math.abs(dz) <= radius then
			return true
		end
	end

	return false
end

return PlacementChecks
