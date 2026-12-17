--!strict
-- Рантайм построек: спавн/очистка модели, каскад без опоры, пересчёт тира, синхронизация TC.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Defenses = require(ReplicatedStorage.Shared.configs.Defenses)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseUpkeep = require(ServerScriptService.Server.Services.Base.BaseUpkeep)
local BuildingValidator = require(ServerScriptService.Server.Services.BuildingValidator)
local DataService = require(ServerScriptService.Server.Services.DataService)
local DefenseService = require(ServerScriptService.Server.Services.DefenseService)
local LootService = require(ServerScriptService.Server.Services.LootService)
local CraftingService = require(ServerScriptService.Server.Services.CraftingService)
local BlueprintService = require(ServerScriptService.Server.Services.BlueprintService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local BaseState = require(ServerScriptService.Server.Services.Base.BaseState)

type Inventory = Types.Inventory
type SavedBuildPiece = Types.SavedBuildPiece
type LivePieceRecord = BaseState.LivePieceRecord
type BaseServiceApi = BaseState.BaseServiceApi

local spawnedByPlayer = BaseState.SpawnedByPlayer
local recordsByUid = BaseState.RecordsByUid
local occupiedSockets = BaseState.OccupiedSockets
local occupiedWorldKeys = BaseState.OccupiedWorldKeys
local openTcByPlayer = BaseState.OpenTcByPlayer
local getOrCreateStructuresFolder = BaseState.GetOrCreateStructuresFolder
local storageMapToInventory = BaseState.StorageMapToInventory
local inventoryToStorageMap = BaseState.InventoryToStorageMap
local isWorkbenchType = BaseState.IsWorkbenchType
local createPieceModel = BaseState.CreatePieceModel
local syncBaseState = BaseState.SyncBaseState

-- API BaseService приходит через Bind (прямой require дал бы цикл).
local BaseService: BaseServiceApi = nil :: any

local BasePieces = {}

function BasePieces.Bind(service: BaseServiceApi)
	BaseService = service
end

local function syncToolCupboardForPlayer(player: Player)
	if player.Parent ~= Players then
		return
	end
	if openTcByPlayer[player] == nil then
		return
	end
	local state = BaseService.BuildToolCupboardState(player)
	if state == nil then
		openTcByPlayer[player] = nil
	end
	Net.GetEvent(Net.Events.ToolCupboardSync):FireClient(player, state)
end

local function recalculateAndSyncBaseTier(player: Player)
	local data = DataService.GetData(player)
	if data == nil then
		return
	end
	local tcPiece = BaseUpkeep.FindToolCupboardPiece(data.Base.Pieces)
	local tier = BaseService.ComputeBaseTier(data.Base.Pieces, tcPiece ~= nil)
	data.Base.BaseTier = tier
	if player.Parent == Players then
		player:SetAttribute("BaseTier", tier)
	end
	if tcPiece ~= nil then
		local record = recordsByUid[tcPiece.Uid]
		if record ~= nil and record.Model.Parent ~= nil then
			record.Model:SetAttribute("BaseTier", tier)
		end
	end
	syncToolCupboardForPlayer(player)
end

local function cleanupPieceRuntime(record: LivePieceRecord)
	recordsByUid[record.Piece.Uid] = nil
	BaseUpkeep.ClearDecayFraction(record.Piece.Uid)
	DefenseService.UnregisterDefense(record.Piece.Uid)
	BuildingValidator.UnregisterSocketsForPiece(record.Piece.Uid, occupiedSockets, occupiedWorldKeys)
	if record.ContainerId ~= nil then
		LootService.UnregisterContainer(record.ContainerId)
	end
	local canonicalType = BuildingGeometry.CanonicalPieceType(record.Piece.PieceType)
	if isWorkbenchType(canonicalType) then
		CraftingService.UnregisterStation(record.Piece.Uid)
	elseif canonicalType == "research_table" then
		BlueprintService.UnregisterResearchTable(record.Piece.Uid)
	end
	if canonicalType == "tool_cupboard" and openTcByPlayer[record.Owner] == record.Piece.Uid then
		openTcByPlayer[record.Owner] = nil
		if record.Owner.Parent == Players then
			Net.GetEvent(Net.Events.ToolCupboardSync):FireClient(record.Owner, nil)
		end
	end
	if record.Model.Parent then
		record.Model:Destroy()
	end
end

local function destroyUnsupportedCascade(player: Player, data: Types.PlayerData): number
	local unsupportedUids = BuildingValidator.FindUnsupportedPieces(data.Base.Pieces, nil)
	if #unsupportedUids == 0 then
		return 0
	end

	local dropSet: { [string]: boolean } = {}
	for _, dropUid in unsupportedUids do
		dropSet[dropUid] = true
	end

	local playerRecords = spawnedByPlayer[player]
	for _, dropUid in unsupportedUids do
		BaseUpkeep.ClearDecayFraction(dropUid)
		local rec = if playerRecords ~= nil then playerRecords[dropUid] else recordsByUid[dropUid]
		if playerRecords ~= nil then
			playerRecords[dropUid] = nil
		end
		if rec ~= nil then
			cleanupPieceRuntime(rec)
		end
	end

	local kept: { SavedBuildPiece } = {}
	for _, piece in data.Base.Pieces do
		if not dropSet[piece.Uid] then
			table.insert(kept, piece)
		end
	end
	data.Base.Pieces = kept
	return #unsupportedUids
end

local function spawnPieceForPlayer(player: Player, piece: SavedBuildPiece)
	local playerRecords = spawnedByPlayer[player]
	if playerRecords == nil then
		playerRecords = {}
		spawnedByPlayer[player] = playerRecords
	end
	if playerRecords[piece.Uid] ~= nil then
		cleanupPieceRuntime(playerRecords[piece.Uid])
		playerRecords[piece.Uid] = nil
	end

	local model, worldCF = createPieceModel(player, piece)
	model.Parent = getOrCreateStructuresFolder()

	local containerId: string? = nil
	local canonicalType = BuildingGeometry.CanonicalPieceType(piece.PieceType)
	local pieceConfig = BuildingConfig.Pieces[canonicalType]
	if canonicalType == "storage_box" then
		local storageSlots = (if pieceConfig then pieceConfig.StorageSlots else nil) or 18
		piece.Storage = piece.Storage or {}
		local registeredId = LootService.RegisterStorageContainer(
			model,
			"Storage Box",
			player.UserId,
			storageSlots,
			storageMapToInventory(piece.Storage, storageSlots),
			function(updatedSlots: Inventory)
				piece.Storage = inventoryToStorageMap(updatedSlots, storageSlots)
			end
		)
		if #registeredId > 0 then
			containerId = registeredId
		end
	elseif canonicalType == "tool_cupboard" and model.PrimaryPart then
		piece.Storage = piece.Storage or {}
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "ToolCupboardPrompt"
		prompt.ActionText = "Open Tool Cupboard"
		prompt.ObjectText = "Tool Cupboard"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = model.PrimaryPart
		prompt.Triggered:Connect(function(triggerPlayer: Player)
			if triggerPlayer ~= player then
				return
			end
			if
				not SecurityService.IsWithinDistance(triggerPlayer, model.PrimaryPart.Position, Types.MAX_LOOT_DISTANCE)
			then
				return
			end
			openTcByPlayer[triggerPlayer] = piece.Uid
			syncToolCupboardForPlayer(triggerPlayer)
		end)
	elseif isWorkbenchType(canonicalType) and model.PrimaryPart then
		CraftingService.RegisterStation(piece.Uid, canonicalType, model.PrimaryPart.Position, player.UserId)
	elseif canonicalType == "research_table" and model.PrimaryPart then
		BlueprintService.RegisterResearchTable(piece.Uid, model, player.UserId)
	elseif Defenses.Get(canonicalType) ~= nil then
		local maxHp = BuildingGeometry.ComputeMaxHp(canonicalType, piece.Tier)
		DefenseService.RegisterDefense({
			Uid = piece.Uid,
			PieceType = canonicalType,
			Model = model,
			BaseWorldCF = worldCF,
			OwnerUserId = player.UserId,
			OwnerPlayer = player,
			IsRaidInstance = false,
			IsQaTest = false,
			PieceRef = piece,
			Hp = piece.Hp,
			MaxHp = maxHp,
			OnSelfDamage = function(defUid: string, dmg: number)
				BaseService.DamagePiece(defUid, dmg, "Tool", nil)
			end,
			OnSelfDestroy = function(defUid: string)
				local rec = recordsByUid[defUid]
				if rec ~= nil then
					BaseService.DamagePiece(defUid, rec.Piece.Hp + 1000, "Explosion", nil)
				end
			end,
			OnStorageChanged = function(_defUid: string)
				syncBaseState(player)
			end,
		})
	end

	local record: LivePieceRecord = {
		Owner = player,
		Piece = piece,
		Model = model,
		CFrame = worldCF,
		ContainerId = containerId,
		LastDamagedAt = piece.LastDamagedAt or 0,
	}
	playerRecords[piece.Uid] = record
	recordsByUid[piece.Uid] = record
	BuildingValidator.RegisterOccupationsForRecord(
		(record :: any) :: BuildingValidator.LivePieceEntry,
		(playerRecords :: any) :: { [string]: BuildingValidator.LivePieceEntry },
		occupiedSockets,
		occupiedWorldKeys
	)
end

BasePieces.SyncToolCupboardForPlayer = syncToolCupboardForPlayer
BasePieces.RecalculateAndSyncBaseTier = recalculateAndSyncBaseTier
BasePieces.CleanupPieceRuntime = cleanupPieceRuntime
BasePieces.DestroyUnsupportedCascade = destroyUnsupportedCascade
BasePieces.SpawnPieceForPlayer = spawnPieceForPlayer

return BasePieces
