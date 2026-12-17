--!strict
-- Сокеты построек: мировые ключи, занятость, совпадающие сокеты, автоподбор сокета.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local ValidatorShared = require(ServerScriptService.Server.Services.Building.ValidatorShared)

type BuildPieceType = Types.BuildPieceType
type BuildSocketDef = Types.BuildSocketDef
type LivePieceEntry = ValidatorShared.LivePieceEntry

local SOCKET_MATCH_EPSILON = ValidatorShared.SOCKET_MATCH_EPSILON

local Sockets = {}

function Sockets.QuantizeSocketWorldKey(worldPos: Vector3, slotCategory: string): string
	local qx = math.floor(worldPos.X + 0.5)
	local qy = math.floor(worldPos.Y + 0.5)
	local qz = math.floor(worldPos.Z + 0.5)
	return string.format("%s:%d:%d:%d", slotCategory, qx, qy, qz)
end

function Sockets.GetWorldSocketKeyForPiece(pieceType: BuildPieceType, worldCF: CFrame): string
	local cfg = BuildingConfig.Pieces[pieceType]
	local category = if cfg ~= nil then cfg.Category else "Unknown"
	local slotCategory = if cfg ~= nil and cfg.IsDefense == true
		then "Defense"
		elseif category == "Stairs" or category == "Deployable" then "Interior"
		else category
	return Sockets.QuantizeSocketWorldKey(worldCF.Position, slotCategory)
end

local function setSocketOccupied(
	occupiedSockets: { [string]: { [string]: string } },
	parentUid: string,
	slotKey: string,
	childUid: string
)
	local map = occupiedSockets[parentUid]
	if map == nil then
		map = {}
		occupiedSockets[parentUid] = map
	end
	map[slotKey] = childUid
end

function Sockets.UnregisterSocketsForPiece(
	uid: string,
	occupiedSockets: { [string]: { [string]: string } },
	occupiedWorldKeys: { [string]: string }
)
	occupiedSockets[uid] = nil
	for _, socketMap in occupiedSockets do
		for socketId, childUid in socketMap do
			if childUid == uid then
				socketMap[socketId] = nil
			end
		end
	end
	for worldKey, childUid in occupiedWorldKeys do
		if childUid == uid then
			occupiedWorldKeys[worldKey] = nil
		end
	end
end

local function markCoincidentalSockets(
	occupiedSockets: { [string]: { [string]: string } },
	parentUid: string,
	parentType: BuildPieceType,
	parentCF: CFrame,
	childUid: string,
	childType: BuildPieceType,
	childPos: Vector3
)
	local childCfg = BuildingConfig.Pieces[childType]
	if childCfg == nil then
		return
	end
	for _, socket in BuildingGeometry.GetPieceSockets(parentType) do
		if socket.Kind == "WallTop" and childCfg.Category == "Floor" then
			for step = 0, 1 do
				if
					BuildingGeometry.DoesPieceOccupySocket(
						parentType,
						parentCF,
						socket,
						childType,
						childPos,
						SOCKET_MATCH_EPSILON,
						step
					)
				then
					setSocketOccupied(
						occupiedSockets,
						parentUid,
						BuildingGeometry.GetSocketSlotKey(socket, childType, step),
						childUid
					)
				end
			end
		elseif
			BuildingGeometry.DoesPieceOccupySocket(
				parentType,
				parentCF,
				socket,
				childType,
				childPos,
				SOCKET_MATCH_EPSILON
			)
		then
			setSocketOccupied(
				occupiedSockets,
				parentUid,
				BuildingGeometry.GetSocketSlotKey(socket, childType),
				childUid
			)
		end
	end
end

function Sockets.RegisterOccupationsForRecord(
	record: LivePieceEntry,
	playerRecords: { [string]: LivePieceEntry },
	occupiedSockets: { [string]: { [string]: string } },
	occupiedWorldKeys: { [string]: string }
)
	local piece = record.Piece
	local pieceCfg = BuildingConfig.Pieces[piece.PieceType]
	if pieceCfg == nil then
		return
	end
	if occupiedSockets[piece.Uid] == nil then
		occupiedSockets[piece.Uid] = {}
	end

	local worldKey = Sockets.GetWorldSocketKeyForPiece(piece.PieceType, record.CFrame)
	occupiedWorldKeys[worldKey] = piece.Uid

	local childPos = record.CFrame.Position
	local parentUid = piece.ParentUid or piece.AnchorUid
	if parentUid ~= nil and piece.SocketId ~= nil then
		local anchorRecord = playerRecords[parentUid]
		if anchorRecord ~= nil then
			local anchorSocket = BuildingGeometry.GetSocketById(anchorRecord.Piece.PieceType, piece.SocketId)
			if anchorSocket ~= nil then
				if anchorSocket.Kind == "WallTop" and pieceCfg.Category == "Floor" then
					for step = 0, 1 do
						local expected = BuildingGeometry.ComputeSnappedCFrame(
							anchorRecord.Piece.PieceType,
							anchorRecord.CFrame,
							anchorSocket,
							piece.PieceType,
							step
						)
						if (expected.Position - childPos).Magnitude <= 1.5 then
							setSocketOccupied(
								occupiedSockets,
								parentUid,
								BuildingGeometry.GetSocketSlotKey(anchorSocket, piece.PieceType, step),
								piece.Uid
							)
							break
						end
					end
				else
					setSocketOccupied(
						occupiedSockets,
						parentUid,
						BuildingGeometry.GetSocketSlotKey(anchorSocket, piece.PieceType),
						piece.Uid
					)
				end
			end
		end
	end

	for otherUid, otherRecord in playerRecords do
		if otherUid ~= piece.Uid then
			markCoincidentalSockets(
				occupiedSockets,
				otherUid,
				otherRecord.Piece.PieceType,
				otherRecord.CFrame,
				piece.Uid,
				piece.PieceType,
				childPos
			)
			markCoincidentalSockets(
				occupiedSockets,
				piece.Uid,
				piece.PieceType,
				record.CFrame,
				otherUid,
				otherRecord.Piece.PieceType,
				otherRecord.CFrame.Position
			)
		end
	end
end

local function findAutoMatchedSocket(
	pieceType: BuildPieceType,
	requestedCF: CFrame,
	playerRecords: { [string]: LivePieceEntry },
	explicitRotStep: number?
): (LivePieceEntry?, BuildSocketDef?, number, CFrame?)
	local bestParent: LivePieceEntry? = nil
	local bestSocket: BuildSocketDef? = nil
	local bestStep = 0
	local bestCF: CFrame? = nil
	local bestDist = SOCKET_MATCH_EPSILON

	for _, parentEntry in playerRecords do
		if parentEntry.Model.Parent ~= nil then
			local parentType = parentEntry.Piece.PieceType
			if BuildingGeometry.CanonicalPieceType(parentType) == "quarter_wall" then
				continue
			end
			for _, socket in BuildingGeometry.GetPieceSockets(parentType) do
				if BuildingGeometry.IsSocketCompatible(parentType, socket, pieceType) then
					local step = BuildingGeometry.InferRotStepFromCFrame(
						parentType,
						parentEntry.CFrame,
						socket,
						pieceType,
						requestedCF,
						explicitRotStep
					)
					local snappedCF =
						BuildingGeometry.ComputeSnappedCFrame(parentType, parentEntry.CFrame, socket, pieceType, step)
					local dist = (snappedCF.Position - requestedCF.Position).Magnitude
					if dist <= bestDist then
						bestDist = dist
						bestParent = parentEntry
						bestSocket = socket
						bestStep = step
						bestCF = snappedCF
					end
				end
			end
		end
	end

	return bestParent, bestSocket, bestStep, bestCF
end

Sockets.FindAutoMatchedSocket = findAutoMatchedSocket

return Sockets
