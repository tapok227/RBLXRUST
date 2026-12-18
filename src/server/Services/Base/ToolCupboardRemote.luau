--!strict
-- Remote-обработчик действий шкафа (TC): хранилище, чертежи, тир, саморейд.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseBlueprints = require(ServerScriptService.Server.Services.Base.BaseBlueprints)
local BaseUpkeep = require(ServerScriptService.Server.Services.Base.BaseUpkeep)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local BaseState = require(ServerScriptService.Server.Services.Base.BaseState)
local BasePieces = require(ServerScriptService.Server.Services.Base.BasePieces)

type Slot = Types.Slot
type BaseServiceApi = BaseState.BaseServiceApi

local spawnedByPlayer = BaseState.SpawnedByPlayer
local recordsByUid = BaseState.RecordsByUid
local occupiedSockets = BaseState.OccupiedSockets
local occupiedWorldKeys = BaseState.OccupiedWorldKeys
local openTcByPlayer = BaseState.OpenTcByPlayer
local raidHooks = BaseState.RaidHooks
local sendBuildFeedback = BaseState.SendBuildFeedback
local syncBaseState = BaseState.SyncBaseState
local syncToolCupboardForPlayer = BasePieces.SyncToolCupboardForPlayer
local recalculateAndSyncBaseTier = BasePieces.RecalculateAndSyncBaseTier
local cleanupPieceRuntime = BasePieces.CleanupPieceRuntime
local spawnPieceForPlayer = BasePieces.SpawnPieceForPlayer

-- API BaseService приходит через Bind (прямой require дал бы цикл).
local BaseService: BaseServiceApi = nil :: any

local ToolCupboardRemote = {}

function ToolCupboardRemote.Bind(service: BaseServiceApi)
	BaseService = service
end

local function getBlueprintLoadDeps(): BaseBlueprints.BlueprintLoadDeps
	return {
		SpawnedByPlayer = spawnedByPlayer,
		RecordsByUid = recordsByUid,
		OccupiedSockets = occupiedSockets,
		OccupiedWorldKeys = occupiedWorldKeys,
		CleanupPieceRuntime = cleanupPieceRuntime,
		SpawnPieceForPlayer = spawnPieceForPlayer,
		RecalculateAndSyncBaseTier = recalculateAndSyncBaseTier,
		SyncBaseState = syncBaseState,
		SyncToolCupboardForPlayer = syncToolCupboardForPlayer,
	}
end

local function onToolCupboardAction(player: Player, actionAny: any, arg1Any: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.ToolCupboardAction) then
		return
	end
	if
		not BaseService.CanBuild(player)
		or DataService.IsTeleporting(player)
		or SecurityService.IsTransactionLocked(player)
	then
		return
	end
	if not SecurityService.IsValidString(actionAny, 1, 24) then
		return
	end
	local action = actionAny :: string

	if action == "Close" then
		openTcByPlayer[player] = nil
		Net.GetEvent(Net.Events.ToolCupboardSync):FireClient(player, nil)
		return
	end

	if SecurityService.GetAliveCharacterRoot(player) == nil then
		return
	end

	local shouldStartSelfRaid = false
	SecurityService.RunLocked(player, "ToolCupboardAction", function()
		if not BaseService.CanBuild(player) then
			return
		end
		local data = DataService.GetData(player)
		if data == nil then
			return
		end
		local tcPiece = BaseUpkeep.FindToolCupboardPiece(data.Base.Pieces)
		if tcPiece == nil then
			openTcByPlayer[player] = nil
			Net.GetEvent(Net.Events.ToolCupboardSync):FireClient(player, nil)
			return
		end

		local playerRecords = spawnedByPlayer[player]
		local tcRecord = if playerRecords ~= nil then playerRecords[tcPiece.Uid] else nil
		if tcRecord == nil or tcRecord.Model.Parent == nil then
			return
		end
		if not SecurityService.IsWithinDistance(player, tcRecord.CFrame.Position, Types.MAX_LOOT_DISTANCE) then
			return
		end

		local tcStorage = tcPiece.Storage or {}
		tcPiece.Storage = tcStorage
		local maxSlots = Config.Upkeep.TcStorageSlots

		if action == "Open" then
			openTcByPlayer[player] = tcPiece.Uid
			syncToolCupboardForPlayer(player)
		elseif action == "StartSelfRaid" then
			openTcByPlayer[player] = nil
			Net.GetEvent(Net.Events.ToolCupboardSync):FireClient(player, nil)
			shouldStartSelfRaid = true
		elseif action == "Deposit" then
			if not SecurityService.IsValidInteger(arg1Any, 1, Types.INVENTORY_SIZE) then
				return
			end
			local playerSlotIndex = arg1Any :: number
			local invSlot = InventoryService.GetSlot(player, playerSlotIndex)
			if invSlot == nil or invSlot.Count <= 0 then
				return
			end
			if table.find(Config.Upkeep.AllowedResourceIds, invSlot.Id) == nil then
				sendBuildFeedback(
					player,
					false,
					"В шкаф можно положить только ресурсы содержания",
					data.Base.BaseTier
				)
				return
			end

			local itemCfg = Items[invSlot.Id]
			local maxStack = if itemCfg ~= nil then itemCfg.MaxStack else 1000
			local remaining = invSlot.Count
			local storageCopy: { [string]: Slot } = {}
			for i = 1, maxSlots do
				local k = tostring(i)
				local existing = tcStorage[k]
				if existing ~= nil then
					storageCopy[k] = { Id = existing.Id, Count = existing.Count }
				end
			end

			for i = 1, maxSlots do
				if remaining <= 0 then
					break
				end
				local k = tostring(i)
				local existing = storageCopy[k]
				if existing ~= nil and existing.Id == invSlot.Id and existing.Count < maxStack then
					local canAdd = math.min(remaining, maxStack - existing.Count)
					if canAdd > 0 then
						existing.Count += canAdd
						remaining -= canAdd
					end
				end
			end

			for i = 1, maxSlots do
				if remaining <= 0 then
					break
				end
				local k = tostring(i)
				if storageCopy[k] == nil then
					local toAdd = math.min(remaining, maxStack)
					if toAdd > 0 then
						storageCopy[k] = { Id = invSlot.Id, Count = toAdd }
						remaining -= toAdd
					end
				end
			end

			local moved = invSlot.Count - remaining
			if moved <= 0 then
				sendBuildFeedback(player, false, "Шкаф (TC) переполнен", data.Base.BaseTier)
				return
			end
			if InventoryService.ConsumeSlot(player, playerSlotIndex, moved) then
				tcPiece.Storage = storageCopy
				openTcByPlayer[player] = tcPiece.Uid
				recalculateAndSyncBaseTier(player)
			end
		elseif action == "Withdraw" then
			if not SecurityService.IsValidInteger(arg1Any, 1, maxSlots) then
				return
			end
			local tcSlotKey = tostring(arg1Any :: number)
			local tcSlot = tcStorage[tcSlotKey]
			if tcSlot == nil or tcSlot.Count <= 0 then
				return
			end
			local remaining = InventoryService.AddItem(player, tcSlot.Id, tcSlot.Count)
			if remaining <= 0 then
				tcStorage[tcSlotKey] = nil
			elseif remaining < tcSlot.Count then
				tcSlot.Count = remaining
			end
			openTcByPlayer[player] = tcPiece.Uid
			recalculateAndSyncBaseTier(player)
		elseif action == "SaveBlueprint" then
			if not SecurityService.IsValidInteger(arg1Any, 1, 2) then
				return
			end
			local ok, msg = BaseBlueprints.SaveBlueprint(player, arg1Any :: number)
			openTcByPlayer[player] = tcPiece.Uid
			syncToolCupboardForPlayer(player)
			sendBuildFeedback(player, ok, msg, data.Base.BaseTier)
		elseif action == "LoadBlueprint" then
			if not SecurityService.IsValidString(arg1Any, 1, 32) then
				return
			end
			local ok, msg = BaseBlueprints.LoadBlueprint(player, arg1Any :: string, getBlueprintLoadDeps())
			openTcByPlayer[player] = tcPiece.Uid
			syncToolCupboardForPlayer(player)
			sendBuildFeedback(player, ok, msg, data.Base.BaseTier)
		end
	end)

	if shouldStartSelfRaid then
		if raidHooks.StartSelfRaid ~= nil then
			BaseService.ClearSessionGhosts(player)
			raidHooks.StartSelfRaid(player)
		else
			sendBuildFeedback(player, false, "Self-Raid test unavailable", BaseService.GetPlayerBaseTier(player))
		end
	end
end

ToolCupboardRemote.OnToolCupboardAction = onToolCupboardAction

return ToolCupboardRemote
