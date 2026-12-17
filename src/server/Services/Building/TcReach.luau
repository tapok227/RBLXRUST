--!strict
-- Досягаемость шкафа (TC): лимит стен до TC для кандидата.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local ValidatorShared = require(ServerScriptService.Server.Services.Building.ValidatorShared)

type BuildPieceType = Types.BuildPieceType
type LivePieceEntry = ValidatorShared.LivePieceEntry
type CandidatePieceInput = ValidatorShared.CandidatePieceInput

local isSurfaceCategory = ValidatorShared.IsSurfaceCategory
local getSurfaceWallYOffset = ValidatorShared.GetSurfaceWallYOffset

local TcReach = {}

function TcReach.CheckMaxWallsToTC(
	playerRecords: { [string]: LivePieceEntry },
	_occupiedSockets: { [string]: { [string]: string } },
	candidatePiece: CandidatePieceInput?,
	excludeUid: string?
): (boolean, string?, number?)
	type SurfaceNode = {
		Uid: string,
		PieceType: BuildPieceType,
		Category: Types.BuildPieceCategory,
		CFrame: CFrame,
	}
	type EdgeBarrier = {
		CFrame: CFrame,
		Cost: number,
	}
	type GraphEdge = {
		To: string,
		Cost: number,
	}

	local EXTERIOR_UID = "__EXTERIOR__"
	local surfaces: { [string]: SurfaceNode } = {}
	local surfaceList: { SurfaceNode } = {}
	local edgeBarriers: { EdgeBarrier } = {}
	local stairsList: { { PieceType: BuildPieceType, CFrame: CFrame, ParentUid: string? } } = {}

	local tcParentUid: string? = nil
	local tcPos: Vector3? = nil

	for uid, record in playerRecords do
		if record.Model.Parent == nil or (excludeUid ~= nil and uid == excludeUid) then
			continue
		end
		local canonical = BuildingGeometry.CanonicalPieceType(record.Piece.PieceType)
		local cfg = BuildingConfig.Pieces[canonical]
		if cfg == nil then
			continue
		end

		if canonical == "tool_cupboard" then
			tcParentUid = record.Piece.ParentUid or record.Piece.AnchorUid
			tcPos = record.CFrame.Position
		elseif
			canonical == "wall"
			or canonical == "window_wall"
			or canonical == "smart_door"
			or canonical == "half_wall"
		then
			table.insert(edgeBarriers, { CFrame = record.CFrame, Cost = 1 })
		elseif canonical == "doorway" then
			local barrierCost = if record.Model:GetAttribute("HasDoor") == true then 1 else 0
			table.insert(edgeBarriers, { CFrame = record.CFrame, Cost = barrierCost })
		elseif isSurfaceCategory(cfg.Category) then
			if canonical == "sloped_roof" then
				table.insert(
					edgeBarriers,
					{ CFrame = record.CFrame * CFrame.new(0, 0, BuildingConfig.GridSize * 0.5), Cost = 1 }
				)
			end
			local node: SurfaceNode = {
				Uid = uid,
				PieceType = canonical,
				Category = cfg.Category,
				CFrame = record.CFrame,
			}
			surfaces[uid] = node
			table.insert(surfaceList, node)
		elseif cfg.Category == "Stairs" then
			table.insert(stairsList, {
				PieceType = canonical,
				CFrame = record.CFrame,
				ParentUid = record.Piece.ParentUid or record.Piece.AnchorUid,
			})
		end
	end

	if candidatePiece ~= nil then
		local candCanonical = BuildingGeometry.CanonicalPieceType(candidatePiece.PieceType)
		local candCfg = BuildingConfig.Pieces[candCanonical]
		if candCfg ~= nil then
			if candCanonical == "tool_cupboard" then
				tcParentUid = candidatePiece.ParentUid
				tcPos = candidatePiece.CFrame.Position
			elseif candCanonical == "wall" or candCanonical == "window_wall" or candCanonical == "half_wall" then
				table.insert(edgeBarriers, { CFrame = candidatePiece.CFrame, Cost = 1 })
			elseif candCanonical == "doorway" then
				table.insert(edgeBarriers, { CFrame = candidatePiece.CFrame, Cost = 0 })
			elseif isSurfaceCategory(candCfg.Category) then
				if candCanonical == "sloped_roof" then
					table.insert(edgeBarriers, {
						CFrame = candidatePiece.CFrame * CFrame.new(0, 0, BuildingConfig.GridSize * 0.5),
						Cost = 1,
					})
				end
				local node: SurfaceNode = {
					Uid = "__CANDIDATE__",
					PieceType = candCanonical,
					Category = candCfg.Category,
					CFrame = candidatePiece.CFrame,
				}
				surfaces["__CANDIDATE__"] = node
				table.insert(surfaceList, node)
			elseif candCfg.Category == "Stairs" then
				table.insert(stairsList, {
					PieceType = candCanonical,
					CFrame = candidatePiece.CFrame,
					ParentUid = candidatePiece.ParentUid,
				})
			end
		end
	end

	if tcPos == nil then
		return true, nil, 0
	end

	local tcHostUid: string? = nil
	if tcParentUid ~= nil and surfaces[tcParentUid] ~= nil then
		tcHostUid = tcParentUid
	else
		local bestDist = 6.0
		for _, node in surfaceList do
			local dx = node.CFrame.Position.X - tcPos.X
			local dz = node.CFrame.Position.Z - tcPos.Z
			local dy = math.abs(node.CFrame.Position.Y - tcPos.Y)
			local xzDist = math.sqrt(dx * dx + dz * dz)
			if dy <= 3.0 and xzDist <= bestDist then
				bestDist = xzDist
				tcHostUid = node.Uid
			end
		end
	end

	if tcHostUid == nil then
		return true, nil, 0
	end

	local function getEdgeBarrierCost(edgeWallPos: Vector3): number
		for _, barrier in edgeBarriers do
			if barrier.Cost > 0 then
				local bp = barrier.CFrame.Position
				local dx = bp.X - edgeWallPos.X
				local dz = bp.Z - edgeWallPos.Z
				local dy = bp.Y - edgeWallPos.Y
				if
					(dx * dx + dz * dz) <= (1.35 * 1.35)
					and dy >= -1.0
					and dy <= (BuildingConfig.WallBodyHeight - 0.5)
				then
					return 1
				end
			end
		end
		return 0
	end

	local function findNeighborAcrossEdge(node: SurfaceNode, edgeWorldPos: Vector3): SurfaceNode?
		local nodeY = node.CFrame.Position.Y
		for _, other in surfaceList do
			if other.Uid ~= node.Uid and math.abs(other.CFrame.Position.Y - nodeY) <= 1.2 then
				for _, otherSocket in BuildingGeometry.GetPieceSockets(other.PieceType) do
					if otherSocket.Kind == "Edge" then
						local otherEdgePos = (other.CFrame * otherSocket.LocalCFrame).Position
						if (otherEdgePos - edgeWorldPos).Magnitude <= 1.35 then
							return other
						end
					end
				end
			end
		end
		return nil
	end

	local adj: { [string]: { GraphEdge } } = {
		[EXTERIOR_UID] = {},
	}
	for _, node in surfaceList do
		adj[node.Uid] = {}
	end

	local function addDirectedEdge(fromUid: string, toUid: string, cost: number)
		table.insert(adj[fromUid], { To = toUid, Cost = cost })
	end

	local function addUndirectedEdge(aUid: string, bUid: string, cost: number)
		addDirectedEdge(aUid, bUid, cost)
		addDirectedEdge(bUid, aUid, cost)
	end

	local function pairKey(a: string, b: string): string
		return if a < b then (a .. "|" .. b) else (b .. "|" .. a)
	end

	for _, node in surfaceList do
		local wallYOffset = getSurfaceWallYOffset(node.Category)
		for _, socket in BuildingGeometry.GetPieceSockets(node.PieceType) do
			if socket.Kind == "Edge" then
				local edgeWorldCF = node.CFrame * socket.LocalCFrame
				local edgeWorldPos = edgeWorldCF.Position
				local edgeWallPos = (edgeWorldCF * CFrame.new(0, wallYOffset, 0)).Position
				local edgeCost = getEdgeBarrierCost(edgeWallPos)
				local neighbor = findNeighborAcrossEdge(node, edgeWorldPos)
				if neighbor ~= nil then
					addDirectedEdge(node.Uid, neighbor.Uid, edgeCost)
				else
					addDirectedEdge(EXTERIOR_UID, node.Uid, edgeCost)
				end
			end
		end
	end

	local hasImmediateCeiling: { [string]: boolean } = {}
	local hasAnyOverheadRoof: { [string]: boolean } = {}
	local connectedPairs: { [string]: boolean } = {}

	-- Connect solid ceiling/floor slabs above lower surfaces (+1 layer) first so stairs cannot bypass solid slabs
	for _, lower in surfaceList do
		local lowerPos = lower.CFrame.Position
		for _, upper in surfaceList do
			if upper.Uid ~= lower.Uid and upper.Category == "Floor" then
				local dy = upper.CFrame.Position.Y - lowerPos.Y
				if dy >= 3.5 then
					local dx = upper.CFrame.Position.X - lowerPos.X
					local dz = upper.CFrame.Position.Z - lowerPos.Z
					local xzDist = math.sqrt(dx * dx + dz * dz)
					if xzDist <= 3.0 then
						hasAnyOverheadRoof[lower.Uid] = true
						if dy <= 12.5 then
							hasImmediateCeiling[lower.Uid] = true
							local pKey = pairKey(lower.Uid, upper.Uid)
							if not connectedPairs[pKey] then
								connectedPairs[pKey] = true
								addUndirectedEdge(lower.Uid, upper.Uid, 1)
							end
						end
					end
				end
			end
		end
	end

	-- Connect unobstructed stairs to adjacent upper floors across shared upper/lower edge
	for _, stair in stairsList do
		local hostNode: SurfaceNode? = if stair.ParentUid ~= nil then surfaces[stair.ParentUid] else nil
		if hostNode == nil then
			local bestDist = 6.0
			for _, node in surfaceList do
				local dx = node.CFrame.Position.X - stair.CFrame.Position.X
				local dz = node.CFrame.Position.Z - stair.CFrame.Position.Z
				local dy = math.abs(node.CFrame.Position.Y - stair.CFrame.Position.Y)
				local xzDist = math.sqrt(dx * dx + dz * dz)
				if dy <= 3.0 and xzDist <= bestDist then
					bestDist = xzDist
					hostNode = node
				end
			end
		end

		if hostNode ~= nil and not hasImmediateCeiling[hostNode.Uid] then
			local hostPos = hostNode.CFrame.Position
			local lowerWallYOffset = getSurfaceWallYOffset(hostNode.Category)
			for _, upper in surfaceList do
				if upper.Uid ~= hostNode.Uid and upper.Category == "Floor" then
					local dy = upper.CFrame.Position.Y - hostPos.Y
					if dy >= 7.0 and dy <= 12.5 then
						local dx = upper.CFrame.Position.X - hostPos.X
						local dz = upper.CFrame.Position.Z - hostPos.Z
						local xzDist = math.sqrt(dx * dx + dz * dz)
						local pKey = pairKey(hostNode.Uid, upper.Uid)
						if xzDist > 3.0 and not connectedPairs[pKey] then
							for _, socket in BuildingGeometry.GetPieceSockets(hostNode.PieceType) do
								if socket.Kind == "Edge" then
									local lowerEdgeCF = hostNode.CFrame * socket.LocalCFrame
									local lowerWallPos = (lowerEdgeCF * CFrame.new(0, lowerWallYOffset, 0)).Position
									local upperEdgePos = lowerEdgeCF.Position + Vector3.new(0, dy, 0)
									local upperWallPos = upperEdgePos + Vector3.new(0, BuildingConfig.FloorThickness, 0)
									local stairEdgeCost =
										math.max(getEdgeBarrierCost(lowerWallPos), getEdgeBarrierCost(upperWallPos))
									local linked = false
									for _, uSock in BuildingGeometry.GetPieceSockets(upper.PieceType) do
										if uSock.Kind == "Edge" then
											local uEdgePos = (upper.CFrame * uSock.LocalCFrame).Position
											if (uEdgePos - upperEdgePos).Magnitude <= 1.5 then
												connectedPairs[pKey] = true
												addUndirectedEdge(hostNode.Uid, upper.Uid, stairEdgeCost)
												linked = true
												break
											end
										end
									end
									if linked then
										break
									end
								end
							end
						end
					end
				end
			end
		end
	end

	-- Open sky surfaces have 0-layer access from exterior
	for _, node in surfaceList do
		if not hasAnyOverheadRoof[node.Uid] then
			addDirectedEdge(EXTERIOR_UID, node.Uid, 0)
		end
	end

	-- 0-1 BFS on deque from EXTERIOR_UID to tcHostUid
	local deque: { [number]: string? } = {}
	local front = 1
	local back = 0
	local dist: { [string]: number } = {}

	dist[EXTERIOR_UID] = 0
	back += 1
	deque[back] = EXTERIOR_UID

	while front <= back do
		local current = deque[front]
		deque[front] = nil
		front += 1
		if current == nil then
			continue
		end
		local curDist = dist[current]
		if curDist == nil then
			continue
		end
		if current == tcHostUid then
			break
		end
		for _, edge in adj[current] do
			local nextDist = curDist + edge.Cost
			local prevDist = dist[edge.To]
			if prevDist == nil or nextDist < prevDist then
				dist[edge.To] = nextDist
				if edge.Cost == 0 then
					front -= 1
					deque[front] = edge.To
				else
					back += 1
					deque[back] = edge.To
				end
			end
		end
	end

	local minLayers = dist[tcHostUid]
	if minLayers == nil or minLayers > Config.MAX_TC_WALL_LAYERS then
		return false,
			"Превышен лимит защиты шкафа: максимум 2 слоя стен до TC",
			minLayers
	end

	return true, nil, minLayers
end

function TcReach.CanReachToolCupboard(
	playerRecords: { [string]: LivePieceEntry },
	occupiedSockets: { [string]: { [string]: string } },
	candidatePiece: CandidatePieceInput?
): (boolean, string?)
	local ok, reason = TcReach.CheckMaxWallsToTC(playerRecords, occupiedSockets, candidatePiece)
	return ok, reason
end

return TcReach
