--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local BaseSerializer = require(ReplicatedStorage.Shared.BaseSerializer)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseBlueprints = require(ServerScriptService.Server.Services.Base.BaseBlueprints)
local BaseGhosts = require(ServerScriptService.Server.Services.Base.BaseGhosts)
local BaseUpkeep = require(ServerScriptService.Server.Services.Base.BaseUpkeep)
local DataService = require(ServerScriptService.Server.Services.DataService)
local DefenseService = require(ServerScriptService.Server.Services.DefenseService)
local ExtractionService = require(ServerScriptService.Server.Services.ExtractionService)
local CrossPlaceTeleport = require(ServerScriptService.Server.Services.TeleportService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local BaseState = require(ServerScriptService.Server.Services.Base.BaseState)
local BasePieces = require(ServerScriptService.Server.Services.Base.BasePieces)
local BuildRemotes = require(ServerScriptService.Server.Services.Base.BuildRemotes)
local RepairRemote = require(ServerScriptService.Server.Services.Base.RepairRemote)
local ToolCupboardRemote = require(ServerScriptService.Server.Services.Base.ToolCupboardRemote)

type ItemBatchEntry = Types.ItemBatchEntry
type SavedBuildPiece = Types.SavedBuildPiece
export type LivePieceRecord = BaseState.LivePieceRecord
export type DamageKind = BaseState.DamageKind
export type RaidHooks = BaseState.RaidHooks

local spawnedByPlayer = BaseState.SpawnedByPlayer
local recordsByUid = BaseState.RecordsByUid
local occupiedSockets = BaseState.OccupiedSockets
local lastBuildActionTime = BaseState.LastBuildActionTime
local teleportInProgress = BaseState.TeleportInProgress
local openTcByPlayer = BaseState.OpenTcByPlayer
local raidHooks = BaseState.RaidHooks
local getOrCreateStructuresFolder = BaseState.GetOrCreateStructuresFolder
local storageMapToInventory = BaseState.StorageMapToInventory
local sendBuildFeedback = BaseState.SendBuildFeedback
local syncBaseState = BaseState.SyncBaseState
local collectCharacterExcludes = BaseState.CollectCharacterExcludes
local syncToolCupboardForPlayer = BasePieces.SyncToolCupboardForPlayer
local recalculateAndSyncBaseTier = BasePieces.RecalculateAndSyncBaseTier
local cleanupPieceRuntime = BasePieces.CleanupPieceRuntime
local destroyUnsupportedCascade = BasePieces.DestroyUnsupportedCascade
local spawnPieceForPlayer = BasePieces.SpawnPieceForPlayer
local onBuildPlaceRequest = BuildRemotes.OnBuildPlaceRequest
local onBuildUpgradeRequest = BuildRemotes.OnBuildUpgradeRequest
local onBuildDemolishRequest = BuildRemotes.OnBuildDemolishRequest
local onBuildRepairRequest = RepairRemote.OnBuildRepairRequest
local onToolCupboardAction = ToolCupboardRemote.OnToolCupboardAction
local isInitialized = false

local BaseService = {}

local getUpkeepDeps: () -> BaseUpkeep.UpkeepDeps

function BaseService.ComputeHourlyUpkeep(pieces: { SavedBuildPiece }): { [string]: number }
	return BaseUpkeep.ComputeHourlyUpkeep(pieces)
end

function BaseService.ComputeBaseTier(pieces: { SavedBuildPiece }, hasActiveTc: boolean): number
	return BaseUpkeep.ComputeBaseTier(pieces, hasActiveTc)
end

function BaseService.GetPlayerBaseTier(player: Player): number
	local data = DataService.GetData(player)
	return if data ~= nil then data.Base.BaseTier else 0
end

function BaseService.BuildToolCupboardState(player: Player): Types.ToolCupboardState?
	return BaseUpkeep.BuildToolCupboardState(player, getUpkeepDeps())
end

getUpkeepDeps = function(): BaseUpkeep.UpkeepDeps
	return {
		SpawnedByPlayer = spawnedByPlayer,
		OccupiedSockets = occupiedSockets,
		StorageMapToInventory = storageMapToInventory,
		CleanupPieceRuntime = cleanupPieceRuntime,
		DestroyUnsupportedCascade = destroyUnsupportedCascade,
		RecalculateAndSyncBaseTier = recalculateAndSyncBaseTier,
		SyncBaseState = syncBaseState,
		SyncToolCupboardForPlayer = syncToolCupboardForPlayer,
		BuildBlueprintsSummary = BaseBlueprints.BuildSummaries,
	}
end

function BaseService.BindRaidHooks(hooks: RaidHooks)
	-- Мутируем таблицу на месте: подмодули держат ссылку BaseState.RaidHooks.
	raidHooks.StartSelfRaid = hooks.StartSelfRaid
end

function BaseService.ClearSessionGhosts(player: Player)
	BaseGhosts.ClearSessionGhosts(player)
end

function BaseService.SpawnSessionDeathGhosts(player: Player): number
	return BaseGhosts.SpawnSessionDeathGhosts(player)
end

local function despawnBaseForPlayer(player: Player)
	BaseService.ClearSessionGhosts(player)
	local playerRecords = spawnedByPlayer[player]
	if playerRecords == nil then
		return
	end
	spawnedByPlayer[player] = nil
	for _, record in playerRecords do
		cleanupPieceRuntime(record)
	end
end

function BaseService.GetBaseOrigin(_player: Player?): CFrame
	local attr = Workspace:GetAttribute("BaseOrigin")
	if typeof(attr) == "CFrame" then
		return attr :: CFrame
	end
	return BaseSerializer.DEFAULT_ORIGIN
end

local function spawnBaseForPlayer(player: Player, data: Types.PlayerData)
	despawnBaseForPlayer(player)
	local originCF = BaseService.GetBaseOrigin(player)

	if #data.Base.Pieces == 0 and type(data.Base.SerializedBlocks) == "string" and #data.Base.SerializedBlocks > 0 then
		local ok, decodedOrErr = BaseUpkeep.UnpackBaseSnapshot(data.Base.SerializedBlocks, originCF)
		if ok then
			data.Base.Pieces = decodedOrErr :: { SavedBuildPiece }
		else
			warn(
				string.format(
					"[BaseService] Failed to unpack SerializedBlocks for %s: %s",
					player.Name,
					tostring(decodedOrErr)
				)
			)
		end
	end

	local validatedPieces, droppedCount =
		BaseUpkeep.ValidateLoadedBasePieces(player, data.Base.Pieces, collectCharacterExcludes())
	if droppedCount > 0 then
		warn(
			string.format(
				"[BaseService] Dropped %d invalid/floating blocks on base load for %s",
				droppedCount,
				player.Name
			)
		)
	end
	data.Base.Pieces = validatedPieces
	data.Base.SerializedBlocks = BaseSerializer.SerializeBase(validatedPieces, originCF)

	for _, piece in data.Base.Pieces do
		spawnPieceForPlayer(player, piece)
	end
	if data.Base.LastUpkeepTimestamp > 0 then
		local offlineElapsed = os.time() - data.Base.LastUpkeepTimestamp
		if offlineElapsed >= Config.Decay.TickIntervalSeconds then
			BaseService.ProcessUpkeepAndDecay(player, offlineElapsed)
		end
	end
	data.Base.LastUpkeepTimestamp = os.time()
	recalculateAndSyncBaseTier(player)
	syncBaseState(player)
	BaseService.SpawnSessionDeathGhosts(player)
end

function BaseService.ProcessUpkeepAndDecay(player: Player, elapsedSeconds: number): boolean
	return BaseUpkeep.ProcessUpkeepAndDecay(player, elapsedSeconds, getUpkeepDeps())
end

local function sendReturnBanner(player: Player, active: boolean, statusText: string?)
	if player.Parent == Players then
		Net.GetEvent(Net.Events.ExtractionStateSync):FireClient(player, {
			Active = active,
			ZoneName = "Base Portal",
			TimeLeft = 0,
			TotalTime = 1,
			StatusText = statusText,
		})
	end
end

local function onRequestReturnToMap(player: Player, mapKeyAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.RequestReturnToMap) or not BaseService.IsBaseMode() then
		return
	end
	if
		teleportInProgress[player]
		or DataService.IsTransferLocked(player)
		or SecurityService.IsTeleportLocked(player)
	then
		return
	end
	local data = DataService.GetData(player)
	if data == nil then
		return
	end
	if SecurityService.GetAliveCharacterRoot(player) == nil then
		return
	end

	local mapKey = if SecurityService.IsValidString(mapKeyAny, 1, 64) then mapKeyAny :: string else "MainMap_Tier1"
	local canAccess, reason = ExtractionService.CanAccessMap(player, mapKey, data.Base.BaseTier)
	if not canAccess then
		local msg = reason or "Недостаточный уровень базы для этой PvP-карты"
		sendBuildFeedback(player, false, msg, data.Base.BaseTier)
		sendReturnBanner(player, true, msg)
		task.delay(3.5, function()
			if player.Parent == Players and not teleportInProgress[player] then
				sendReturnBanner(player, false, nil)
			end
		end)
		return
	end

	local maps = Config.Maps :: { [string]: { Key: string, Name: string, PlaceId: number, RequiredBaseTier: number } }
	local mapCfg = maps[mapKey]
	local targetPlaceId = if mapCfg ~= nil then mapCfg.PlaceId else Config.Places.MainMap
	local targetMapName = if mapCfg ~= nil then mapCfg.Name else "PvP Map"

	teleportInProgress[player] = true
	BaseService.ClearSessionGhosts(player)

	task.spawn(function()
		local receipt = CrossPlaceTeleport.TransferPlayer(player, {
			TargetPlaceId = targetPlaceId,
			Reason = "ReturnToMap",
			MapKey = mapKey,
			TeleportData = {
				FromPlaceId = game.PlaceId,
				OwnerUserId = player.UserId,
				Mode = "Raid",
				TargetMapKey = mapKey,
			},
			OnStatus = function(statusText: string)
				if RunService:IsStudio() then
					sendReturnBanner(player, true, string.format("Deploying to %s (Studio Simulation)", targetMapName))
				elseif #statusText > 0 then
					sendReturnBanner(player, true, string.format("Saving base & deploying to %s...", targetMapName))
				end
			end,
			OnFailure = function(reasonText: string)
				teleportInProgress[player] = nil
				if #reasonText > 0 then
					sendBuildFeedback(player, false, reasonText, data.Base.BaseTier)
				end
				sendReturnBanner(player, false, nil)
			end,
		})

		if not receipt.Success then
			teleportInProgress[player] = nil
		end
	end)
end

function BaseService.IsBaseMode(): boolean
	if Workspace:GetAttribute("RaidServerMode") == true then
		return false
	end
	if game.PlaceId == Config.Places.PlayerBase and game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0 then
		return false
	end
	return game.PlaceId == Config.Places.PlayerBase
		or (RunService:IsStudio() and Workspace:GetAttribute("ForceBaseMode") == true)
end

function BaseService.CanBuild(player: Player): boolean
	if player.Parent ~= Players then
		return false
	end
	if Workspace:GetAttribute("RaidServerMode") == true or player:GetAttribute("InRaid") == true then
		return false
	end
	return not DataService.IsTeleporting(player) and not SecurityService.IsTeleportLocked(player)
end

function BaseService.DamagePiece(
	uid: string,
	rawDamage: number,
	damageKind: DamageKind,
	_attacker: Player?
): (boolean, boolean)
	if not SecurityService.IsFiniteNumber(rawDamage) or rawDamage <= 0 then
		return false, false
	end
	local record = recordsByUid[uid]
	if record == nil or record.Model.Parent == nil then
		return false, false
	end

	local tierCfg = BuildingConfig.Tiers[record.Piece.Tier] or BuildingConfig.Tiers.wood
	local finalDamage: number
	if damageKind == "Explosion" then
		finalDamage = BuildingConfig.ComputeExplosionDamage(
			rawDamage,
			record.Piece.PieceType,
			record.Piece.Tier,
			record.Model:GetAttribute("HasDoor") == true
		)
	else
		finalDamage = math.max(1, math.floor(rawDamage * tierCfg.ToolDamageMultiplier + 0.5))
	end

	local nowClock = os.clock()
	local nowServer = Workspace:GetServerTimeNow()
	record.LastDamagedAt = nowClock
	record.Piece.LastDamagedAt = nowClock
	record.Model:SetAttribute("LastDamagedAt", nowClock)
	record.Model:SetAttribute("LastDamagedServerTime", nowServer)
	record.Model:SetAttribute("RaidBlockUntil", nowServer + BuildingConfig.UpgradeRaidBlockSeconds)

	record.Piece.Hp -= finalDamage
	if record.Piece.Hp <= 0 then
		local owner = record.Owner
		local data = DataService.GetData(owner)
		local playerRecords = spawnedByPlayer[owner]
		if playerRecords ~= nil then
			playerRecords[uid] = nil
		end
		cleanupPieceRuntime(record)
		if data ~= nil then
			for index, piece in data.Base.Pieces do
				if piece.Uid == uid then
					table.remove(data.Base.Pieces, index)
					break
				end
			end
			destroyUnsupportedCascade(owner, data)
			recalculateAndSyncBaseTier(owner)
			syncBaseState(owner)
		end
		return true, true
	end

	record.Model:SetAttribute("Health", record.Piece.Hp)
	record.Model:SetAttribute("Hp", record.Piece.Hp)
	DefenseService.UpdateDefenseHp(uid, record.Piece.Hp, nil)
	local maxHp = BuildingGeometry.ComputeMaxHp(record.Piece.PieceType, record.Piece.Tier)
	BuildingGeometry.ApplyWearVisuals(record.Model, record.Piece.PieceType, record.Piece.Tier, record.Piece.Hp, maxHp)
	syncBaseState(record.Owner)
	return true, false
end

function BaseService.GetLivePieceModelsInRadius(origin: Vector3, radius: number): { { Uid: string, Model: Model } }
	local result: { { Uid: string, Model: Model } } = {}
	for uid, record in recordsByUid do
		if
			record.Model.Parent ~= nil
			and (record.CFrame.Position - origin).Magnitude <= radius + BuildingConfig.GridSize
		then
			table.insert(result, { Uid = uid, Model = record.Model })
		end
	end
	return result
end

function BaseService.GetPlayerPieces(player: Player): { SavedBuildPiece }
	local data = DataService.GetData(player)
	return if data ~= nil then table.clone(data.Base.Pieces) else {}
end

function BaseService.SerializePlayerBase(player: Player): string?
	local data = DataService.GetData(player)
	if data == nil then
		return nil
	end
	BaseUpkeep.SyncPieceStatesFromModels(data.Base.Pieces, spawnedByPlayer[player])
	local encoded = BaseSerializer.SerializeBase(data.Base.Pieces, BaseService.GetBaseOrigin(player))
	data.Base.SerializedBlocks = encoded
	return encoded
end

function BaseService.LoadSerializedBase(player: Player, encoded: string): (boolean, string)
	local data = DataService.GetData(player)
	if data == nil then
		return false, "Player data not loaded"
	end
	local originCF = BaseService.GetBaseOrigin(player)
	local ok, decodedOrErr = BaseUpkeep.UnpackBaseSnapshot(encoded, originCF)
	if not ok then
		return false, tostring(decodedOrErr)
	end

	local excludes = collectCharacterExcludes()
	local existingRecords = spawnedByPlayer[player]
	if existingRecords ~= nil then
		for _, rec in existingRecords do
			table.insert(excludes, rec.Model)
		end
	end

	local validated, dropped =
		BaseUpkeep.ValidateLoadedBasePieces(player, decodedOrErr :: { SavedBuildPiece }, excludes)
	despawnBaseForPlayer(player)
	data.Base.Pieces = validated
	data.Base.SerializedBlocks = BaseSerializer.SerializeBase(validated, originCF)
	for _, piece in data.Base.Pieces do
		spawnPieceForPlayer(player, piece)
	end
	recalculateAndSyncBaseTier(player)
	syncBaseState(player)
	return true, string.format("Loaded %d blocks (dropped %d)", #validated, dropped)
end

function BaseService.GetStorageContainerId(player: Player, uid: string): string?
	local playerRecords = spawnedByPlayer[player]
	local record = if playerRecords ~= nil then playerRecords[uid] else nil
	return if record ~= nil then record.ContainerId else nil
end

function BaseService.DepositScrapToToolCupboard(player: Player, amount: number): number
	return BaseUpkeep.DepositScrapToToolCupboard(player, amount, getUpkeepDeps())
end

function BaseService.DepositItemsToPlayerBase(player: Player, items: { ItemBatchEntry }): (number, number)
	return BaseUpkeep.DepositItemsToPlayerBase(player, items, getUpkeepDeps())
end

function BaseService.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	Net.InitServer()
	getOrCreateStructuresFolder()

	Net.GetEvent(Net.Events.BuildPlaceRequest).OnServerEvent:Connect(onBuildPlaceRequest)
	Net.GetEvent(Net.Events.BuildUpgradeRequest).OnServerEvent:Connect(onBuildUpgradeRequest)
	Net.GetEvent(Net.Events.BuildDemolishRequest).OnServerEvent:Connect(onBuildDemolishRequest)
	Net.GetEvent(Net.Events.BuildRepairRequest).OnServerEvent:Connect(onBuildRepairRequest)
	Net.GetEvent(Net.Events.RequestReturnToMap).OnServerEvent:Connect(onRequestReturnToMap)
	Net.GetEvent(Net.Events.ToolCupboardAction).OnServerEvent:Connect(onToolCupboardAction)

	DataService.OnBeforeUnload(function(player: Player, data: Types.PlayerData)
		BaseUpkeep.SyncPieceStatesFromModels(data.Base.Pieces, spawnedByPlayer[player])
		data.Base.SerializedBlocks = BaseSerializer.SerializeBase(data.Base.Pieces, BaseService.GetBaseOrigin(player))
		data.Base.LastUpkeepTimestamp = os.time()
	end)

	DataService.OnDataLoaded(function(player: Player, data: Types.PlayerData)
		local isRaidJoin = false
		local ok, joinData = pcall(function()
			return player:GetJoinData()
		end)
		if
			ok
			and type(joinData) == "table"
			and type(joinData.TeleportData) == "table"
			and (joinData.TeleportData.Mode == "Raid" or joinData.TeleportData.Mode == "RaidDefense")
		then
			isRaidJoin = true
		end
		local canSpawn = not isRaidJoin
			and Workspace:GetAttribute("RaidServerMode") ~= true
			and player:GetAttribute("InRaid") ~= true
			and (BaseService.IsBaseMode() or RunService:IsStudio())
		if canSpawn then
			spawnBaseForPlayer(player, data)
		end
	end)

	if RunService:IsStudio() then
		Workspace:GetAttributeChangedSignal("ForceBaseMode"):Connect(function()
			if BaseService.IsBaseMode() or RunService:IsStudio() then
				getOrCreateStructuresFolder()
				for _, player in Players:GetPlayers() do
					local data = DataService.GetData(player)
					if data ~= nil and spawnedByPlayer[player] == nil then
						spawnBaseForPlayer(player, data)
					end
				end
			else
				for _, player in Players:GetPlayers() do
					despawnBaseForPlayer(player)
				end
			end
		end)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		despawnBaseForPlayer(player)
		lastBuildActionTime[player] = nil
		teleportInProgress[player] = nil
		openTcByPlayer[player] = nil
		BaseUpkeep.ClearPlayerState(player)
	end)

	task.spawn(function()
		while true do
			task.wait(Config.Decay.TickIntervalSeconds)
			if BaseService.IsBaseMode() or RunService:IsStudio() then
				for _, player in Players:GetPlayers() do
					if spawnedByPlayer[player] ~= nil and DataService.GetData(player) ~= nil then
						SecurityService.RunLocked(player, "UpkeepDecayTick", function()
							BaseService.ProcessUpkeepAndDecay(player, Config.Decay.TickIntervalSeconds)
						end)
					end
				end
			end
		end
	end)
end

BasePieces.Bind(BaseService)
BuildRemotes.Bind(BaseService)
RepairRemote.Bind(BaseService)
ToolCupboardRemote.Bind(BaseService)
return BaseService
