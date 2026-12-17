--!strict
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local TeleportService = game:GetService("TeleportService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseService = require(ServerScriptService.Server.Services.BaseService)
local CraftingService = require(ServerScriptService.Server.Services.CraftingService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local DefenseService = require(ServerScriptService.Server.Services.DefenseService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local LootService = require(ServerScriptService.Server.Services.LootService)
local RaidExplosives = require(ServerScriptService.Server.Services.Raid.RaidExplosives)
local RaidIntel = require(ServerScriptService.Server.Services.Raid.RaidIntel)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local RaidState = require(ServerScriptService.Server.Services.Raid.RaidState)
local RaidDefender = require(ServerScriptService.Server.Services.Raid.RaidDefender)
local RaidStash = require(ServerScriptService.Server.Services.Raid.RaidStash)
local RaidPieces = require(ServerScriptService.Server.Services.Raid.RaidPieces)
local RaidLifecycle = require(ServerScriptService.Server.Services.Raid.RaidLifecycle)
local RaidRemotes = require(ServerScriptService.Server.Services.Raid.RaidRemotes)
local RaidPlacement = require(ServerScriptService.Server.Services.Raid.RaidPlacement)

type Slot = Types.Slot
type Inventory = Types.Inventory
type ItemBatchEntry = Types.ItemBatchEntry
type SavedBuildPiece = Types.SavedBuildPiece
type BaseData = Types.BaseData
type RaidIntelPool = Types.RaidIntelPool
type RaidHudState = Types.RaidHudState
type ExplosionParams = Types.ExplosionParams
type ExplosionResult = Types.ExplosionResult

local getAliveCharacterParts = RaidState.GetAliveCharacterParts
local buildRaidHudState = RaidState.BuildRaidHudState
local sendBuildFeedback = RaidState.SendBuildFeedback
local getDefaultSpawnPosition = RaidState.GetDefaultSpawnPosition
local STUDIO_MOCK_RAID_ORIGIN = RaidState.STUDIO_MOCK_RAID_ORIGIN
local RAID_ALARM_TOPIC = RaidState.RAID_ALARM_TOPIC
local activeSessions = RaidState.ActiveSessions
local activeSessionByRaidId = RaidState.ActiveSessionByRaidId
local activeSessionByTargetUserId = RaidState.ActiveSessionByTargetUserId
local pendingDefenseAlarms = RaidState.PendingDefenseAlarms
local lastListRequest = RaidState.LastListRequest
local lastExplosivePlaceTime = RaidState.LastExplosivePlaceTime
local teleportInProgress = RaidState.TeleportInProgress
local pendingTeleports = RaidState.PendingTeleports

local deliverDefenseReports = RaidDefender.DeliverDefenseReports
local recordDefenseReport = RaidDefender.RecordDefenseReport
local attachDefenderToSession = RaidDefender.AttachDefenderToSession
local dispatchAlarmToOnlinePlayer = RaidDefender.DispatchAlarmToOnlinePlayer
local onRaidAlarmResponse = RaidDefender.OnRaidAlarmResponse

local notifyRaiderDamaged = RaidStash.NotifyRaiderDamaged

local damageRaidPiece = RaidPieces.DamageRaidPiece
local getExplosionDeps = RaidPieces.GetExplosionDeps

local cleanupSession = RaidLifecycle.CleanupSession
local restoreSelfRaidInventory = RaidLifecycle.RestoreSelfRaidInventory
local finishSelfRaidReturn = RaidLifecycle.FinishSelfRaidReturn
local finishRaidSession = RaidLifecycle.FinishRaidSession
local createRaidSessionRecord = RaidLifecycle.CreateRaidSessionRecord
local startRaidSession = RaidLifecycle.StartRaidSession

local onRaidListRequest = RaidRemotes.OnRaidListRequest
local onRaidRefreshRequest = RaidRemotes.OnRaidRefreshRequest
local onStartRaidRequest = RaidRemotes.OnStartRaidRequest
local onRaidExtractRequest = RaidRemotes.OnRaidExtractRequest
local onRaidTcHackRequest = RaidRemotes.OnRaidTcHackRequest
local onRaidAbandonRequest = RaidRemotes.OnRaidAbandonRequest
local onTeleportInitFailed = RaidRemotes.OnTeleportInitFailed

local onRaidBuildPlaceRequest = RaidPlacement.OnRaidBuildPlaceRequest
local onPlaceExplosiveRequest = RaidPlacement.OnPlaceExplosiveRequest

local nextSelfRaidSeq = 0
local isInitialized = false

local RaidService = {}

RaidStash.Bind({
	FinishRaidSession = finishRaidSession,
})

function RaidService.HasExplosionLineOfSight(
	blastOrigin: Vector3,
	targetModel: Model,
	excludeInstances: { Instance }?,
	isCharacterTarget: boolean?
): boolean
	return RaidExplosives.HasExplosionLineOfSight(blastOrigin, targetModel, excludeInstances, isCharacterTarget)
end

function RaidService.TriggerExplosion(params: ExplosionParams): ExplosionResult
	return RaidExplosives.TriggerExplosion(params, getExplosionDeps())
end

function RaidService.TriggerEmpPulse(
	origin: Vector3,
	radius: number,
	duration: number,
	attacker: Player?,
	projectileId: string?
): number
	return RaidExplosives.TriggerEmpPulse(origin, radius, duration, attacker, projectileId)
end

function RaidService.TriggerSmokeCloud(
	origin: Vector3,
	duration: number,
	attacker: Player?,
	projectileId: string?
): Model?
	return RaidExplosives.TriggerSmokeCloud(origin, duration, attacker, projectileId)
end

function RaidService.NotifyRaiderDamaged(player: Player)
	notifyRaiderDamaged(player)
end

function RaidService.DamageRaidPiece(
	uid: string,
	rawDamage: number,
	damageKind: string,
	attacker: Player?
): (boolean, boolean)
	return damageRaidPiece(uid, rawDamage, damageKind, attacker)
end

function RaidService.GetIntelPool(player: Player, tier: number): RaidIntelPool
	return RaidIntel.GetIntelPool(player, tier)
end

function RaidService.RefreshIntelPool(player: Player, tier: number, paid: boolean): (boolean, string, RaidIntelPool?)
	return RaidIntel.RefreshIntelPool(player, tier, paid)
end

local function cloneBaseDataForRaid(source: BaseData): BaseData
	local clonedPieces: { SavedBuildPiece } = {}
	for _, piece in source.Pieces do
		local copiedStorage: { [string]: Slot }? = nil
		if type(piece.Storage) == "table" then
			copiedStorage = {}
			for k, s in piece.Storage do
				if type(s) == "table" and type(s.Id) == "string" and type(s.Count) == "number" then
					(copiedStorage :: { [string]: Slot })[k] = { Id = s.Id, Count = s.Count }
				end
			end
		end
		table.insert(clonedPieces, {
			Uid = piece.Uid,
			PieceType = piece.PieceType,
			Tier = piece.Tier,
			PosX = piece.PosX,
			PosY = piece.PosY,
			PosZ = piece.PosZ,
			RotY = piece.RotY,
			ParentUid = piece.ParentUid,
			AnchorUid = piece.AnchorUid,
			SocketId = piece.SocketId,
			MountSurface = piece.MountSurface,
			Hp = piece.Hp,
			LastDamagedAt = piece.LastDamagedAt,
			Storage = copiedStorage,
			GridX = piece.GridX,
			GridY = piece.GridY,
			GridZ = piece.GridZ,
		})
	end
	return {
		Pieces = clonedPieces,
		BaseTier = source.BaseTier,
		LastUpkeepTimestamp = source.LastUpkeepTimestamp,
	}
end

local function onPlayerDataLoaded(player: Player, _data: Types.PlayerData)
	local ok, joinData = pcall(function()
		return player:GetJoinData()
	end)
	local teleportData = if ok
			and type(joinData) == "table"
			and type(joinData.TeleportData) == "table"
		then joinData.TeleportData
		else nil

	if game.PlaceId == Config.Places.PlayerBase and teleportData ~= nil and teleportData.Mode == "RaidDefense" then
		local targetUserIdAny = teleportData.TargetUserId
		local targetUserId = if SecurityService.IsValidInteger(targetUserIdAny)
			then math.floor(targetUserIdAny :: number)
			else 0
		local raidId = if type(teleportData.RaidId) == "string" then teleportData.RaidId else ""
		local session = if #raidId > 0 then activeSessionByRaidId[raidId] else nil
		if session == nil and targetUserId > 0 then
			session = activeSessionByTargetUserId[targetUserId]
		end
		if session ~= nil and not session.Extracting and session.TargetUserId == player.UserId then
			attachDefenderToSession(session, player)
		else
			sendBuildFeedback(
				player,
				false,
				"Рейд уже завершён — возвращение на базу"
			)
			task.delay(1.5, function()
				if player.Parent ~= Players or teleportInProgress[player] then
					return
				end
				teleportInProgress[player] = true
				SecurityService.SetTeleportLock(player, true)
				if DataService.ReleaseForTeleport(player) then
					local opts = Instance.new("TeleportOptions")
					opts:SetTeleportData({
						FromPlaceId = game.PlaceId,
						OwnerUserId = player.UserId,
						Mode = "Base",
					})
					pcall(function()
						TeleportService:TeleportAsync(Config.Places.PlayerBase, { player }, opts)
					end)
				else
					DataService.RestoreAfterFailedTeleport(player)
					teleportInProgress[player] = nil
					SecurityService.SetTeleportLock(player, false)
				end
			end)
		end
		return
	end

	local isRaidJoin = game.PlaceId == Config.Places.PlayerBase and teleportData ~= nil and teleportData.Mode == "Raid"

	if not isRaidJoin then
		deliverDefenseReports(player)
		return
	end

	local targetUserIdAny = teleportData.TargetUserId
	if not SecurityService.IsValidInteger(targetUserIdAny) then
		return
	end
	local targetUserId = math.floor(targetUserIdAny :: number)
	local targetName = if type(teleportData.TargetName) == "string" and #teleportData.TargetName > 0
		then teleportData.TargetName
		else RaidIntel.ResolveTargetName(targetUserId)

	local presetTier = DataService.GetPresetTier(targetUserId)
	local targetBaseTier = if presetTier ~= nil
		then presetTier
		elseif SecurityService.IsValidInteger(teleportData.TargetBaseTier) then math.clamp(
			math.floor(teleportData.TargetBaseTier :: number),
			1,
			3
		)
		else RaidIntel.ResolveTargetTier(targetUserId)

	Workspace:SetAttribute("RaidServerMode", true)

	local baseData: BaseData? = nil
	if targetUserId > 0 then
		baseData = DataService.LoadBaseSnapshot(targetUserId)
	end
	if baseData == nil or #baseData.Pieces == 0 then
		baseData = RaidIntel.BuildPresetBaseForTarget(targetBaseTier, targetUserId)
	end

	if activeSessions[player] ~= nil then
		cleanupSession(activeSessions[player])
		activeSessions[player] = nil
	end

	local launchScrap = if SecurityService.IsValidInteger(teleportData.LaunchScrapValue)
		then math.max(0, math.floor(teleportData.LaunchScrapValue :: number))
		else 0
	local reservedCode = if type(teleportData.ReservedAccessCode) == "string"
		then teleportData.ReservedAccessCode
		else nil
	local session = createRaidSessionRecord(
		player,
		targetUserId,
		targetName,
		targetBaseTier,
		Vector3.zero,
		false,
		nil,
		false,
		launchScrap,
		reservedCode,
		nil
	)
	startRaidSession(session, baseData :: BaseData)
end

function RaidService.EnterStudioMockRaid(player: Player, targetUserId: number, initialSpentScrap: number?): boolean
	if not RunService:IsStudio() or player.Parent ~= Players then
		return false
	end
	if activeSessions[player] ~= nil then
		return false
	end

	CraftingService.CancelCraftForPlayer(player, true, false)

	local returnPos = getDefaultSpawnPosition()
	local _, hrp, _ = getAliveCharacterParts(player)
	if hrp ~= nil then
		returnPos = hrp.Position + Vector3.new(0, 1, 0)
	end

	local targetBaseTier = RaidIntel.ResolveTargetTier(targetUserId)
	local baseData: BaseData? = nil
	if targetUserId > 0 then
		baseData = DataService.LoadBaseSnapshot(targetUserId)
	end
	if baseData == nil or #baseData.Pieces == 0 then
		baseData = RaidIntel.BuildPresetBaseForTarget(targetBaseTier, targetUserId)
	end

	local targetName = RaidIntel.ResolveTargetName(targetUserId)
	local session = createRaidSessionRecord(
		player,
		targetUserId,
		targetName,
		targetBaseTier,
		STUDIO_MOCK_RAID_ORIGIN,
		true,
		returnPos,
		false,
		initialSpentScrap
	)
	startRaidSession(session, baseData :: BaseData)
	return true
end

function RaidService.StartSelfRaid(player: Player): boolean
	if player.Parent ~= Players then
		return false
	end
	if
		activeSessions[player] ~= nil
		or teleportInProgress[player]
		or DataService.IsTeleporting(player)
		or SecurityService.IsTeleportLocked(player)
	then
		return false
	end
	if Workspace:GetAttribute("RaidServerMode") == true then
		return false
	end

	local data = DataService.GetData(player)
	if data == nil or #data.Base.Pieces == 0 then
		sendBuildFeedback(player, false, "Build a base before starting a Self-Raid defense test")
		return false
	end

	CraftingService.CancelCraftForPlayer(player, true, false)
	LootService.CloseContainerForPlayer(player, true)
	BaseService.ClearSessionGhosts(player)

	local returnPos = getDefaultSpawnPosition()
	local _, hrp, _ = getAliveCharacterParts(player)
	if hrp ~= nil then
		returnPos = hrp.Position + Vector3.new(0, 1, 0)
	end

	local realSnapshot = InventoryService.GetSnapshot(player)
	local copiedBase = cloneBaseDataForRaid(data.Base)
	local baseTier = math.clamp(math.max(1, data.Base.BaseTier), 1, 3)

	player:SetAttribute("InSelfRaid", true)
	InventoryService.ClearInventory(player)
	InventoryService.AddItems(player, Config.Raid.SelfRaidKit :: { ItemBatchEntry })

	nextSelfRaidSeq += 1
	local arenaOffset = Vector3.new(((nextSelfRaidSeq - 1) % 6) * 400, 0, 0)
	local arenaOrigin = STUDIO_MOCK_RAID_ORIGIN + arenaOffset
	local session = createRaidSessionRecord(
		player,
		player.UserId,
		string.format("%s (Self-Raid)", player.DisplayName),
		baseTier,
		arenaOrigin,
		true,
		returnPos,
		true,
		0
	)
	session.SavedInventorySnapshot = realSnapshot
	startRaidSession(session, copiedBase)
	return true
end

function RaidService.EndSelfRaid(player: Player, reason: string?): boolean
	local session = activeSessions[player]
	if session == nil or not session.IsSelfRaid then
		return false
	end
	finishSelfRaidReturn(player, session, reason or "Self-Raid test ended — inventory restored")
	return true
end

function RaidService.IsPlayerInRaid(player: Player): boolean
	return activeSessions[player] ~= nil
end

function RaidService.GetActiveSessionInfo(player: Player): RaidHudState?
	local session = activeSessions[player]
	if session == nil then
		return nil
	end
	return buildRaidHudState(session, nil)
end

function RaidService.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	Net.InitServer()

	DefenseService.BindRaidHooks({
		TriggerExplosion = RaidService.TriggerExplosion,
		NotifyRaiderDamaged = RaidService.NotifyRaiderDamaged,
	})
	BaseService.BindRaidHooks({
		StartSelfRaid = RaidService.StartSelfRaid,
	})

	Net.GetEvent(Net.Events.RaidListRequest).OnServerEvent:Connect(onRaidListRequest)
	Net.GetEvent(Net.Events.RaidRefreshRequest).OnServerEvent:Connect(onRaidRefreshRequest)
	Net.GetEvent(Net.Events.StartRaidRequest).OnServerEvent:Connect(onStartRaidRequest)
	Net.GetEvent(Net.Events.BuildPlaceRequest).OnServerEvent:Connect(onRaidBuildPlaceRequest)
	Net.GetEvent(Net.Events.PlaceExplosiveRequest).OnServerEvent:Connect(onPlaceExplosiveRequest)
	Net.GetEvent(Net.Events.RaidExtractRequest).OnServerEvent:Connect(onRaidExtractRequest)
	Net.GetEvent(Net.Events.RaidTcHackRequest).OnServerEvent:Connect(onRaidTcHackRequest)
	Net.GetEvent(Net.Events.RaidAbandonRequest).OnServerEvent:Connect(onRaidAbandonRequest)
	Net.GetEvent(Net.Events.RaidAlarmResponse).OnServerEvent:Connect(onRaidAlarmResponse)
	TeleportService.TeleportInitFailed:Connect(onTeleportInitFailed)

	if not RunService:IsStudio() then
		task.spawn(function()
			local ok, err = pcall(function()
				MessagingService:SubscribeAsync(RAID_ALARM_TOPIC, function(message: any)
					if type(message) ~= "table" or type(message.Data) ~= "table" then
						return
					end
					local data = message.Data :: { [string]: any }
					local targetIdAny = data.TargetUserId
					if type(targetIdAny) ~= "number" then
						return
					end
					local targetPlayer = Players:GetPlayerByUserId(math.floor(targetIdAny))
					if targetPlayer ~= nil then
						dispatchAlarmToOnlinePlayer(targetPlayer, data)
					end
				end)
			end)
			if not ok then
				warn(string.format("[RaidService] MessagingService SubscribeAsync failed: %s", tostring(err)))
			end
		end)
	end

	DataService.OnBeforeUnload(function(player: Player, data: Types.PlayerData)
		local session = activeSessions[player]
		if session ~= nil and session.IsSelfRaid and session.SavedInventorySnapshot ~= nil then
			local restored: Inventory = {}
			for i = 1, Types.INVENTORY_SIZE do
				local slot = session.SavedInventorySnapshot[i]
				if slot ~= nil then
					restored[i] = { Id = slot.Id, Count = slot.Count }
				end
			end
			data.Inventory = restored
			session.SavedInventorySnapshot = nil
		end
	end)

	DataService.OnDataLoaded(onPlayerDataLoaded)

	Players.PlayerRemoving:Connect(function(player: Player)
		local session = activeSessions[player]
		if session ~= nil then
			restoreSelfRaidInventory(player, session)
			if not session.Extracting and not session.TcCaptured then
				recordDefenseReport(
					session,
					true,
					string.format("%s disconnected before capturing TC", player.DisplayName)
				)
			end
			activeSessions[player] = nil
			cleanupSession(session)
		end
		RaidIntel.ClearPlayerState(player)
		pendingDefenseAlarms[player] = nil
		for _, activeSess in activeSessions do
			if activeSess.Defender == player then
				activeSess.Defender = nil
				if activeSess.DefenderJanitor ~= nil then
					activeSess.DefenderJanitor:Destroy()
					activeSess.DefenderJanitor = nil
				end
			end
		end
		lastListRequest[player] = nil
		lastExplosivePlaceTime[player] = nil
		teleportInProgress[player] = nil
		pendingTeleports[player] = nil
	end)
end

RaidRemotes.Bind({
	EnterStudioMockRaid = RaidService.EnterStudioMockRaid,
})

return RaidService
