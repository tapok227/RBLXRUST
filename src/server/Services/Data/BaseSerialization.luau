--!strict
-- Вынесено из DataService.luau (фаза 2 REFACTOR_PLAN). Тела функций перенесены без изменений.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local BaseSerializer = require(ReplicatedStorage.Shared.BaseSerializer)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local Serialization = require(ServerScriptService.Server.Services.Data.Serialization)

type Slot = Types.Slot
type BuildTier = Types.BuildTier
type SavedBuildPiece = Types.SavedBuildPiece
type BaseData = Types.BaseData
type DefenseMountSurface = Types.DefenseMountSurface
type BaseBlueprintSlot = Types.BaseBlueprintSlot

local deserializeStorage = Serialization.deserializeStorage
local isValidFiniteInteger = Serialization.isValidFiniteInteger
local isValidMountSurface = Serialization.isValidMountSurface
local serializeStorage = Serialization.serializeStorage

local BaseSerialization = {}

local MAX_BASE_BLUEPRINT_SLOTS = 2
local BLUEPRINT_TIER_SEQUENCE: { BuildTier } = { "wood", "stone", "metal", "armored" }

local function getBaseOrigin(): CFrame
	local attr = Workspace:GetAttribute("BaseOrigin")
	if typeof(attr) == "CFrame" then
		return attr :: CFrame
	end
	return BaseSerializer.DEFAULT_ORIGIN
end

local function computeBlueprintCostFromBlocks(blocks: { SavedBuildPiece }): { [string]: number }
	local costMap: { [string]: number } = {}
	for _, block in blocks do
		local canonical = BuildingGeometry.CanonicalPieceType(block.PieceType)
		local pieceCfg = BuildingConfig.Pieces[canonical]
		if canonical ~= "tool_cupboard" and pieceCfg ~= nil then
			for resId, amt in pieceCfg.Cost do
				if amt > 0 then
					costMap[resId] = (costMap[resId] or 0) + amt
				end
			end
			if pieceCfg.Upgradeable then
				local targetTierCfg = BuildingConfig.Tiers[block.Tier]
				local targetRank = if targetTierCfg ~= nil then targetTierCfg.Rank else 1
				for _, seqTier in BLUEPRINT_TIER_SEQUENCE do
					local seqCfg = BuildingConfig.Tiers[seqTier]
					if
						seqCfg ~= nil
						and seqCfg.Rank > 1
						and seqCfg.Rank <= targetRank
						and seqCfg.UpgradeCost ~= nil
					then
						for resId, amt in seqCfg.UpgradeCost do
							if amt > 0 then
								costMap[resId] = (costMap[resId] or 0) + amt
							end
						end
					end
				end
			end
		end
	end
	return costMap
end

local function sanitizeBlueprintCost(rawCost: any): { [string]: number }?
	if type(rawCost) ~= "table" then
		return nil
	end
	local cost: { [string]: number } = {}
	for resId, amt in rawCost do
		if Types.IsValidString(resId, 1, 64) and isValidFiniteInteger(amt) and (amt :: number) > 0 then
			cost[resId :: string] = math.floor(amt :: number)
		end
	end
	return cost
end

local function deserializeBaseBlueprints(rawMap: any): { [string]: BaseBlueprintSlot }
	local result: { [string]: BaseBlueprintSlot } = {}
	if type(rawMap) ~= "table" then
		return result
	end
	for slotIdx = 1, MAX_BASE_BLUEPRINT_SLOTS do
		local key = tostring(slotIdx)
		local rawSlot = rawMap[key]
		if type(rawSlot) ~= "table" then
			continue
		end

		local slotName = if type(rawSlot.Name) == "string" and #rawSlot.Name > 0
			then string.sub(rawSlot.Name, 1, 48)
			else string.format("Планировка #%d", slotIdx)
		local savedAt = if isValidFiniteInteger(rawSlot.SavedAt) and (rawSlot.SavedAt :: number) >= 0
			then math.floor(rawSlot.SavedAt :: number)
			else 0

		if type(rawSlot.EncodedBlocks) == "string" and #rawSlot.EncodedBlocks > 0 then
			local ok, decoded = BaseSerializer.DeserializeBase(rawSlot.EncodedBlocks, CFrame.identity)
			if ok and type(decoded) == "table" and #(decoded :: { SavedBuildPiece }) > 0 then
				local blocks = decoded :: { SavedBuildPiece }
				local cost = sanitizeBlueprintCost(rawSlot.Cost) or computeBlueprintCostFromBlocks(blocks)
				result[key] = {
					Id = string.format("slot_%d", slotIdx),
					Name = slotName,
					SavedAt = savedAt,
					EncodedBlocks = rawSlot.EncodedBlocks,
					PieceCount = #blocks,
					Cost = cost,
				}
				continue
			end
		end

		if type(rawSlot.Pieces) == "table" then
			local tempBlocks: { SavedBuildPiece } = {}
			for _, rawEntry in rawSlot.Pieces do
				if
					type(rawEntry) == "table"
					and type(rawEntry.PieceType) == "string"
					and SecurityService.IsFiniteNumber(rawEntry.RelX)
					and SecurityService.IsFiniteNumber(rawEntry.RelY)
					and SecurityService.IsFiniteNumber(rawEntry.RelZ)
				then
					local canonical = BuildingGeometry.CanonicalPieceType(rawEntry.PieceType)
					local pieceCfg = BuildingConfig.Pieces[canonical]
					if pieceCfg ~= nil then
						local tier: BuildTier = if type(rawEntry.Tier) == "string"
								and BuildingConfig.Tiers[rawEntry.Tier :: BuildTier] ~= nil
							then rawEntry.Tier :: BuildTier
							else "wood"
						local relRotY = if SecurityService.IsFiniteNumber(rawEntry.RelRotY)
							then BuildingGeometry.QuantizeYaw30(rawEntry.RelRotY :: number)
							else 0
						local mountSurface: DefenseMountSurface? = if rawEntry.MountSurface == "Floor"
								or rawEntry.MountSurface == "Wall"
								or rawEntry.MountSurface == "Ceiling"
							then rawEntry.MountSurface :: DefenseMountSurface
							else nil
						local maxHp = BuildingGeometry.ComputeMaxHp(canonical, tier)
						table.insert(tempBlocks, {
							Uid = string.format("bp_%d_%d", slotIdx, #tempBlocks + 1),
							PieceType = canonical,
							Tier = tier,
							PosX = rawEntry.RelX :: number,
							PosY = rawEntry.RelY :: number,
							PosZ = rawEntry.RelZ :: number,
							RotY = relRotY,
							MountSurface = mountSurface,
							Hp = maxHp,
						})
					end
				end
				if #tempBlocks >= BuildingConfig.MaxPiecesPerBase then
					break
				end
			end
			if #tempBlocks > 0 then
				local encoded = BaseSerializer.SerializeBase(tempBlocks, CFrame.identity)
				result[key] = {
					Id = string.format("slot_%d", slotIdx),
					Name = slotName,
					SavedAt = savedAt,
					EncodedBlocks = encoded,
					PieceCount = #tempBlocks,
					Cost = computeBlueprintCostFromBlocks(tempBlocks),
				}
			end
		end
	end
	return result
end

local function serializeBaseBlueprints(blueprints: { [string]: BaseBlueprintSlot }?): { [string]: BaseBlueprintSlot }
	return deserializeBaseBlueprints(blueprints)
end

local function deserializeBase(rawBase: any): BaseData
	local pieces: { SavedBuildPiece } = {}
	if type(rawBase) ~= "table" then
		return {
			Pieces = pieces,
			BaseTier = 0,
			LastUpkeepTimestamp = 0,
			SerializedBlocks = "",
		}
	end

	local rawBaseTier = rawBase.BaseTier
	local baseTier = if isValidFiniteInteger(rawBaseTier)
		then math.clamp(math.floor(rawBaseTier :: number), 0, 3)
		else 0
	local rawTimestamp = rawBase.LastUpkeepTimestamp
	local lastUpkeepTimestamp = if isValidFiniteInteger(rawTimestamp) and (rawTimestamp :: number) >= 0
		then math.floor(rawTimestamp :: number)
		else 0

	if type(rawBase.SerializedBlocks) == "string" and #rawBase.SerializedBlocks > 0 then
		local ok, decodedOrErr = BaseSerializer.DeserializeBase(rawBase.SerializedBlocks, getBaseOrigin())
		if ok and type(decodedOrErr) == "table" then
			pieces = decodedOrErr :: { SavedBuildPiece }
			local sidecar = rawBase.ContainerSidecar
			if type(sidecar) == "table" then
				for idx, piece in pieces do
					local pieceCfg = BuildingConfig.Pieces[piece.PieceType]
					if pieceCfg ~= nil and pieceCfg.StorageSlots ~= nil then
						piece.Storage = deserializeStorage(sidecar[tostring(idx)], pieceCfg.StorageSlots)
					end
				end
			end
			return {
				Pieces = pieces,
				BaseTier = baseTier,
				LastUpkeepTimestamp = lastUpkeepTimestamp,
				SerializedBlocks = rawBase.SerializedBlocks,
			}
		else
			warn(
				string.format(
					"[DataService] Failed to deserialize Base.SerializedBlocks (%s); falling back to legacy Pieces",
					tostring(decodedOrErr)
				)
			)
		end
	end

	if type(rawBase.Pieces) ~= "table" then
		return {
			Pieces = pieces,
			BaseTier = baseTier,
			LastUpkeepTimestamp = lastUpkeepTimestamp,
			SerializedBlocks = "",
		}
	end

	local seenUids: { [string]: boolean } = {}
	for _, rawPiece in rawBase.Pieces do
		if #pieces >= BuildingConfig.MaxPiecesPerBase then
			break
		end
		if type(rawPiece) ~= "table" then
			continue
		end

		local uid = rawPiece.Uid
		local rawPieceType = rawPiece.PieceType
		if type(uid) ~= "string" or #uid == 0 or #uid > 64 or seenUids[uid] then
			continue
		end
		if type(rawPieceType) ~= "string" then
			continue
		end

		local pieceType = BuildingGeometry.CanonicalPieceType(rawPieceType)
		local pieceConfig = BuildingConfig.Pieces[pieceType]
		if pieceConfig == nil then
			continue
		end

		local rawTier = rawPiece.Tier
		local tier: BuildTier = if type(rawTier) == "string"
				and BuildingConfig.Tiers[rawTier :: BuildTier] ~= nil
			then rawTier :: BuildTier
			else "wood"
		if not pieceConfig.Upgradeable then
			tier = "wood"
		end

		local tierConfig = BuildingConfig.Tiers[tier]
		local posX: number
		local posY: number
		local posZ: number
		local rotY: number

		if
			SecurityService.IsFiniteNumber(rawPiece.PosX)
			and SecurityService.IsFiniteNumber(rawPiece.PosY)
			and SecurityService.IsFiniteNumber(rawPiece.PosZ)
			and SecurityService.IsFiniteNumber(rawPiece.RotY)
		then
			local rx = rawPiece.PosX :: number
			local ry = rawPiece.PosY :: number
			local rz = rawPiece.PosZ :: number
			if math.abs(rx) > 2000 or math.abs(rz) > 2000 or ry < -50 or ry > 500 then
				continue
			end
			posX = rx
			posY = ry
			posZ = rz
			rotY = BuildingGeometry.QuantizeYaw30(rawPiece.RotY :: number)
		else
			local gridX = rawPiece.GridX
			local gridY = rawPiece.GridY
			local gridZ = rawPiece.GridZ
			local legacyRotY = rawPiece.RotY
			if
				not isValidFiniteInteger(gridX)
				or gridX < BuildingConfig.GridMinXZ
				or gridX > BuildingConfig.GridMaxXZ
				or not isValidFiniteInteger(gridY)
				or gridY < BuildingConfig.GridMinY
				or gridY > BuildingConfig.GridMaxY
				or not isValidFiniteInteger(gridZ)
				or gridZ < BuildingConfig.GridMinXZ
				or gridZ > BuildingConfig.GridMaxXZ
				or not isValidFiniteInteger(legacyRotY)
				or BuildingConfig.ValidRotations[legacyRotY] ~= true
			then
				continue
			end
			local legacyCF = BuildingGeometry.ConvertLegacyGridPiece(
				pieceType,
				gridX :: number,
				gridY :: number,
				gridZ :: number,
				legacyRotY :: number
			)
			posX = legacyCF.Position.X
			posY = legacyCF.Position.Y
			posZ = legacyCF.Position.Z
			rotY = BuildingGeometry.QuantizeYaw30(BuildingGeometry.ExtractYawDegrees(legacyCF))
		end

		local rawParent = if SecurityService.IsValidString(rawPiece.ParentUid, 1, 64)
			then rawPiece.ParentUid :: string
			elseif SecurityService.IsValidString(rawPiece.AnchorUid, 1, 64) then rawPiece.AnchorUid :: string
			else nil
		local socketId: string? = if SecurityService.IsValidString(rawPiece.SocketId, 1, 32)
			then rawPiece.SocketId :: string
			else nil
		local lastDamagedAt: number? = if SecurityService.IsFiniteNumber(rawPiece.LastDamagedAt)
				and (rawPiece.LastDamagedAt :: number) >= 0
			then rawPiece.LastDamagedAt :: number
			else nil

		local maxHp = math.floor(pieceConfig.BaseHp * tierConfig.HpMultiplier + 0.5)
		local rawHp = rawPiece.Hp
		local hp = if type(rawHp) == "number"
				and rawHp == rawHp
				and math.abs(rawHp) ~= math.huge
			then math.clamp(math.floor(rawHp + 0.5), 1, maxHp)
			else maxHp

		local storage: { [string]: Slot }? = nil
		if pieceConfig.StorageSlots ~= nil then
			storage = deserializeStorage(rawPiece.Storage, pieceConfig.StorageSlots)
		end

		local mountSurface: DefenseMountSurface? = if isValidMountSurface(rawPiece.MountSurface)
			then rawPiece.MountSurface :: DefenseMountSurface
			else nil

		seenUids[uid] = true
		table.insert(pieces, {
			Uid = uid,
			PieceType = pieceType,
			Tier = tier,
			PosX = posX,
			PosY = posY,
			PosZ = posZ,
			RotY = rotY,
			ParentUid = rawParent,
			AnchorUid = rawParent,
			SocketId = socketId,
			MountSurface = mountSurface,
			Hp = hp,
			LastDamagedAt = lastDamagedAt,
			Storage = storage,
			HasCodeLock = if rawPiece.HasCodeLock == true then true else nil,
			IsDoorOpen = if rawPiece.IsDoorOpen == true then true else nil,
			LinkedHbhfSensor = if rawPiece.LinkedHbhfSensor == true then true else nil,
			HasDoor = if rawPiece.HasDoor == true then true else nil,
		})
	end

	local serializedBlocks = if #pieces > 0 then BaseSerializer.SerializeBase(pieces, getBaseOrigin()) else ""
	return {
		Pieces = pieces,
		BaseTier = baseTier,
		LastUpkeepTimestamp = lastUpkeepTimestamp,
		SerializedBlocks = serializedBlocks,
	}
end

local function serializeBase(baseData: BaseData): BaseData
	if type(baseData) ~= "table" then
		return {
			Pieces = {},
			BaseTier = 0,
			LastUpkeepTimestamp = 0,
			SerializedBlocks = "",
			ContainerSidecar = {},
		}
	end

	local baseTier = if isValidFiniteInteger(baseData.BaseTier)
		then math.clamp(math.floor(baseData.BaseTier), 0, 3)
		else 0
	local lastUpkeepTimestamp = if isValidFiniteInteger(baseData.LastUpkeepTimestamp)
			and baseData.LastUpkeepTimestamp >= 0
		then math.floor(baseData.LastUpkeepTimestamp)
		else 0

	local rawPieces = if type(baseData.Pieces) == "table" then baseData.Pieces else {}
	if #rawPieces == 0 and type(baseData.SerializedBlocks) == "string" and #baseData.SerializedBlocks > 0 then
		return {
			Pieces = {},
			BaseTier = baseTier,
			LastUpkeepTimestamp = lastUpkeepTimestamp,
			SerializedBlocks = baseData.SerializedBlocks,
			ContainerSidecar = if type(baseData.ContainerSidecar) == "table" then baseData.ContainerSidecar else {},
		}
	end

	local validPieces: { SavedBuildPiece } = {}
	local sidecar: { [string]: { [string]: Slot } } = {}

	for _, piece in rawPieces do
		if #validPieces >= BuildingConfig.MaxPiecesPerBase then
			break
		end
		if
			type(piece) == "table"
			and type(piece.PieceType) == "string"
			and SecurityService.IsFiniteNumber(piece.PosX)
			and SecurityService.IsFiniteNumber(piece.PosY)
			and SecurityService.IsFiniteNumber(piece.PosZ)
		then
			local canonicalType = BuildingGeometry.CanonicalPieceType(piece.PieceType)
			local pieceConfig = BuildingConfig.Pieces[canonicalType]
			if pieceConfig ~= nil then
				local parentUid = piece.ParentUid or piece.AnchorUid
				local mountSurface: DefenseMountSurface? = if isValidMountSurface(piece.MountSurface)
					then piece.MountSurface :: DefenseMountSurface
					else nil
				local normalizedPiece: SavedBuildPiece = {
					Uid = piece.Uid,
					PieceType = canonicalType,
					Tier = if BuildingConfig.Tiers[piece.Tier] ~= nil and pieceConfig.Upgradeable
						then piece.Tier
						else "wood",
					PosX = piece.PosX,
					PosY = piece.PosY,
					PosZ = piece.PosZ,
					RotY = if SecurityService.IsFiniteNumber(piece.RotY) then piece.RotY else 0,
					ParentUid = parentUid,
					AnchorUid = parentUid,
					SocketId = piece.SocketId,
					MountSurface = mountSurface,
					Hp = piece.Hp,
					LastDamagedAt = piece.LastDamagedAt,
					HasCodeLock = piece.HasCodeLock,
					IsDoorOpen = piece.IsDoorOpen,
					LinkedHbhfSensor = piece.LinkedHbhfSensor,
					HasDoor = piece.HasDoor,
				}
				table.insert(validPieces, normalizedPiece)
				if pieceConfig.StorageSlots ~= nil then
					local slotStorage = serializeStorage(piece.Storage, pieceConfig.StorageSlots)
					if next(slotStorage) ~= nil then
						sidecar[tostring(#validPieces)] = slotStorage
					end
				end
			end
		end
	end

	local serializedBlocks = if #validPieces > 0 then BaseSerializer.SerializeBase(validPieces, getBaseOrigin()) else ""
	return {
		Pieces = {},
		BaseTier = baseTier,
		LastUpkeepTimestamp = lastUpkeepTimestamp,
		SerializedBlocks = serializedBlocks,
		ContainerSidecar = sidecar,
	}
end

BaseSerialization.deserializeBase = deserializeBase
BaseSerialization.deserializeBaseBlueprints = deserializeBaseBlueprints
BaseSerialization.serializeBase = serializeBase
BaseSerialization.serializeBaseBlueprints = serializeBaseBlueprints

return BaseSerialization
