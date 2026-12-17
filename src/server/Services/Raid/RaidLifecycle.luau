--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Janitor = require(ReplicatedStorage.Shared.Janitor)
local BuildingValidator = require(ServerScriptService.Server.Services.BuildingValidator)
local CraftingService = require(ServerScriptService.Server.Services.CraftingService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local DefenseService = require(ServerScriptService.Server.Services.DefenseService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local LootService = require(ServerScriptService.Server.Services.LootService)
local RaidOutpost = require(ServerScriptService.Server.Services.Raid.RaidOutpost)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local RaidState = require(ServerScriptService.Server.Services.Raid.RaidState)
local RaidDefender = require(ServerScriptService.Server.Services.Raid.RaidDefender)
local RaidStash = require(ServerScriptService.Server.Services.Raid.RaidStash)
local RaidPieces = require(ServerScriptService.Server.Services.Raid.RaidPieces)

type BaseData = Types.BaseData
type RaidSession = RaidState.RaidSession

local getOrCreateFolder = RaidState.GetOrCreateFolder
local sendRaidHud = RaidState.SendRaidHud
local syncSessionHud = RaidState.SyncSessionHud
local sendBuildFeedback = RaidState.SendBuildFeedback
local teleportCharacterToPosition = RaidState.TeleportCharacterToPosition
local applySpawnProtection = RaidState.ApplySpawnProtection
local getDefaultSpawnPosition = RaidState.GetDefaultSpawnPosition
local RAID_DURATION = RaidState.RAID_DURATION
local activeSessions = RaidState.ActiveSessions
local activeSessionByRaidId = RaidState.ActiveSessionByRaidId
local activeSessionByTargetUserId = RaidState.ActiveSessionByTargetUserId
local teleportInProgress = RaidState.TeleportInProgress
local pendingTeleports = RaidState.PendingTeleports

local recordDefenseReport = RaidDefender.RecordDefenseReport
local returnDefenderAfterRaid = RaidDefender.ReturnDefenderAfterRaid
local triggerActiveRaidAlarm = RaidDefender.TriggerActiveRaidAlarm

local cancelTcHack = RaidStash.CancelTcHack
local stopExtractionSiren = RaidStash.StopExtractionSiren
local cancelStashExtraction = RaidStash.CancelStashExtraction
local tryExtractFromRaid = RaidStash.TryExtractFromRaid

local destroyRaidPiece = RaidPieces.DestroyRaidPiece
local spawnRaidTargetBase = RaidPieces.SpawnRaidTargetBase

local RaidLifecycle = {}

local function cleanupSession(session: RaidSession)
	session.ExtractionCountdownActive = false
	stopExtractionSiren(session)
	session.Janitor:Destroy()
	if session.DefenderJanitor ~= nil then
		session.DefenderJanitor:Destroy()
		session.DefenderJanitor = nil
	end
	if session.Defender ~= nil and session.Defender.Parent == Players then
		session.Defender:SetAttribute("DefendingRaid", false)
	end
	session.Defender = nil
	if activeSessionByRaidId[session.RaidId] == session then
		activeSessionByRaidId[session.RaidId] = nil
	end
	if activeSessionByTargetUserId[session.TargetUserId] == session then
		activeSessionByTargetUserId[session.TargetUserId] = nil
	end

	for _, explosive in session.ActiveExplosives do
		explosive.CancelFlag = true
		if explosive.Part.Parent then
			explosive.Part:Destroy()
		end
	end
	table.clear(session.ActiveExplosives)

	local uids: { string } = {}
	for uid in session.Pieces do
		table.insert(uids, uid)
	end
	for _, uid in uids do
		destroyRaidPiece(session, uid, false)
	end

	if session.ExtractionStashContainerId ~= nil then
		LootService.DestroyContainer(session.ExtractionStashContainerId)
		session.ExtractionStashContainerId = nil
	end
	if session.SupplyCrateContainerId ~= nil then
		LootService.DestroyContainer(session.SupplyCrateContainerId)
		session.SupplyCrateContainerId = nil
	end
	if session.OutpostWorkbenchId ~= nil then
		CraftingService.UnregisterStation(session.OutpostWorkbenchId)
		session.OutpostWorkbenchId = nil
	end

	for _, rRecord in session.RaiderPieces do
		if rRecord.Model.Parent then
			rRecord.Model:Destroy()
		end
	end
	table.clear(session.RaiderPieces)
	table.clear(session.RaiderOccupiedSockets)
	table.clear(session.RaiderOccupiedWorldKeys)

	if session.ExtractionStashModel and session.ExtractionStashModel.Parent then
		session.ExtractionStashModel:Destroy()
		session.ExtractionStashModel = nil
	end
	if session.SupplyCrateModel and session.SupplyCrateModel.Parent then
		session.SupplyCrateModel:Destroy()
		session.SupplyCrateModel = nil
	end
	if session.ExtractionTerminalModel and session.ExtractionTerminalModel.Parent then
		session.ExtractionTerminalModel:Destroy()
		session.ExtractionTerminalModel = nil
	end
	if session.OutpostZoneModel and session.OutpostZoneModel.Parent then
		session.OutpostZoneModel:Destroy()
		session.OutpostZoneModel = nil
	end
	if session.ArenaGroundPart and session.ArenaGroundPart.Parent then
		session.ArenaGroundPart:Destroy()
		session.ArenaGroundPart = nil
	end

	for _, containerId in session.DroppedContainerIds do
		LootService.DestroyContainer(containerId)
	end
	table.clear(session.DroppedContainerIds)
end

local function restoreSelfRaidInventory(player: Player, session: RaidSession)
	if session.IsSelfRaid and session.SavedInventorySnapshot ~= nil then
		local snapshot = session.SavedInventorySnapshot
		session.SavedInventorySnapshot = nil
		if DataService.GetData(player) ~= nil then
			InventoryService.RestoreSnapshot(player, snapshot)
		end
	end
	if player.Parent == Players then
		player:SetAttribute("InSelfRaid", false)
	end
end

local function finishSelfRaidReturn(player: Player, session: RaidSession, statusText: string?)
	restoreSelfRaidInventory(player, session)
	activeSessions[player] = nil
	cleanupSession(session)
	if player.Parent == Players then
		player:SetAttribute("InRaid", false)
		player:SetAttribute("InSelfRaid", false)
	end
	SecurityService.SetTeleportLock(player, false)

	local returnPos = session.ReturnPosition or getDefaultSpawnPosition()
	teleportCharacterToPosition(player, returnPos)

	sendRaidHud(player, {
		Active = false,
		TargetName = session.TargetName,
		TargetBaseTier = session.TargetBaseTier,
		TimeLeft = 0,
		StatusText = statusText,
	})
end

local function completeStudioReturn(player: Player, session: RaidSession, statusText: string?)
	if session.IsSelfRaid then
		finishSelfRaidReturn(player, session, statusText)
		return
	end
	returnDefenderAfterRaid(session, statusText)
	DataService.ReleaseForTeleport(player)
	DataService.RestoreAfterFailedTeleport(player)

	activeSessions[player] = nil
	cleanupSession(session)
	player:SetAttribute("InRaid", false)
	SecurityService.SetTeleportLock(player, false)

	local returnPos = session.ReturnPosition or getDefaultSpawnPosition()
	teleportCharacterToPosition(player, returnPos)

	sendRaidHud(player, {
		Active = false,
		TargetName = session.TargetName,
		TargetBaseTier = session.TargetBaseTier,
		TimeLeft = 0,
		StatusText = statusText,
	})
end

local function finishRaidSession(player: Player, statusText: string?, delayForRespawn: boolean?)
	local session = activeSessions[player]
	if session == nil or session.Extracting then
		return
	end
	session.Extracting = true
	session.ExtractionCountdownActive = false
	stopExtractionSiren(session)
	cancelTcHack(session, nil)
	for uid in session.Pieces do
		DefenseService.UnregisterDefense(uid)
	end
	CraftingService.CancelCraftForPlayer(player, true, false)
	SecurityService.SetTeleportLock(player, true)
	LootService.CloseContainerForPlayer(player, true)

	if session.IsStudioMock then
		if delayForRespawn then
			session.PendingReturnOnRespawn = true
			sendRaidHud(player, {
				Active = true,
				TargetName = session.TargetName,
				TargetBaseTier = session.TargetBaseTier,
				TimeLeft = 0,
				StatusText = statusText or "Raid failed — returning to PlayerBase...",
				TcCaptured = session.TcCaptured,
				LivesLeft = session.LivesLeft,
				MaxLives = session.MaxLives,
				StashItemCount = 0,
				CanExtract = false,
			})
			task.delay(6.0, function()
				if activeSessions[player] == session and session.PendingReturnOnRespawn then
					session.PendingReturnOnRespawn = false
					completeStudioReturn(player, session, statusText)
				end
			end)
			return
		end
		completeStudioReturn(player, session, statusText)
		return
	end

	returnDefenderAfterRaid(session, statusText)

	if teleportInProgress[player] then
		session.Extracting = false
		SecurityService.SetTeleportLock(player, false)
		return
	end
	teleportInProgress[player] = true

	sendRaidHud(player, {
		Active = true,
		TargetName = session.TargetName,
		TargetBaseTier = session.TargetBaseTier,
		TimeLeft = 0,
		StatusText = statusText or "Returning to PlayerBase...",
		TcCaptured = session.TcCaptured,
		LivesLeft = session.LivesLeft,
		MaxLives = session.MaxLives,
		StashItemCount = RaidOutpost.CountStashItems(session),
		CanExtract = false,
	})

	local released = DataService.ReleaseForTeleport(player)
	if not released then
		warn(string.format("[RaidService] Failed to release profile after raid for %s", player.Name))
		DataService.RestoreAfterFailedTeleport(player)
		teleportInProgress[player] = nil
		session.Extracting = false
		SecurityService.SetTeleportLock(player, false)
		return
	end

	if player.Parent ~= Players then
		activeSessions[player] = nil
		cleanupSession(session)
		teleportInProgress[player] = nil
		SecurityService.SetTeleportLock(player, false)
		return
	end

	local options = Instance.new("TeleportOptions")
	options:SetTeleportData({
		FromPlaceId = game.PlaceId,
		OwnerUserId = player.UserId,
		RaiderUserId = player.UserId,
		Mode = "Base",
	})

	pendingTeleports[player] = {
		TargetPlaceId = Config.Places.PlayerBase,
		Options = options,
		IsReturningToMap = true,
		TargetName = session.TargetName,
	}

	local ok, err = pcall(function()
		TeleportService:TeleportAsync(Config.Places.PlayerBase, { player }, options)
	end)
	if not ok then
		warn(string.format("[RaidService] Return TeleportAsync error for %s: %s", player.Name, tostring(err)))
		pendingTeleports[player] = nil
		teleportInProgress[player] = nil
		session.Extracting = false
		SecurityService.SetTeleportLock(player, false)
		DataService.RestoreAfterFailedTeleport(player)
	end
end

local function failRaidSession(player: Player, reason: string, delayForRespawn: boolean?)
	local session = activeSessions[player]
	if session == nil or session.Extracting then
		return
	end
	recordDefenseReport(session, true, string.format("%s's raid failed (%s)", player.DisplayName, reason))
	finishRaidSession(player, reason, delayForRespawn)
end

local function getOutpostDeps(): RaidOutpost.OutpostDeps
	return {
		GetOrCreateFolder = getOrCreateFolder,
		ActiveSessions = activeSessions,
		SyncSessionHud = syncSessionHud,
		TryExtractFromRaid = tryExtractFromRaid,
		FailRaidSession = failRaidSession,
	}
end

local function bindRaiderCharacter(session: RaidSession, character: Model)
	if activeSessions[session.Raider] ~= session then
		return
	end
	if session.PendingReturnOnRespawn then
		session.PendingReturnOnRespawn = false
		task.defer(function()
			if activeSessions[session.Raider] == session then
				completeStudioReturn(session.Raider, session, "All raid lives lost — returned to PlayerBase")
			end
		end)
		return
	end

	local humanoidInst = character:WaitForChild("Humanoid", 5)
	if not humanoidInst or not humanoidInst:IsA("Humanoid") then
		return
	end
	local humanoid = humanoidInst :: Humanoid
	local prevHealth = humanoid.Health
	local diedHandled = false

	session.Janitor:Add(humanoid.HealthChanged:Connect(function(newHp: number)
		if activeSessions[session.Raider] ~= session then
			return
		end
		if newHp < prevHealth - 0.1 then
			session.LastDamagedAt = os.clock()
			cancelTcHack(session, "Взлом TC прерван: получен урон")
		end
		prevHealth = newHp
	end))

	session.Janitor:Add(humanoid.Died:Connect(function()
		if diedHandled or activeSessions[session.Raider] ~= session or session.Extracting then
			return
		end
		diedHandled = true
		cancelTcHack(session, nil)
		if session.ExtractionCountdownActive then
			cancelStashExtraction(
				session,
				"Экстракция прервана: рейдер погиб! Лут остался в ExtractionStash"
			)
		end
		session.LivesSpent += 1
		if not session.IsSelfRaid then
			local hrp = character:FindFirstChild("HumanoidRootPart")
			local deathPos = if hrp and hrp:IsA("BasePart") then hrp.Position else character:GetPivot().Position
			if
				not BuildingValidator.IsPointInRaidOutpostOrBuffer(
					deathPos,
					Config.Raid.OutpostGhostBufferMargin,
					session.OutpostOrigin
				)
			then
				local causeAttr = character:GetAttribute("LastDamageSource")
				local causeText = if typeof(causeAttr) == "string" and #causeAttr > 0
					then causeAttr
					else "Killed during Raid"
				local localOffset = deathPos - session.Origin
				table.insert(session.DeathPoints, {
					PosX = localOffset.X,
					PosY = localOffset.Y,
					PosZ = localOffset.Z,
					Cause = causeText,
					RaiderName = session.Raider.DisplayName,
				})
			end
		end
		session.LivesLeft = math.max(0, session.LivesLeft - 1)
		if session.LivesLeft > 0 then
			local msg = string.format(
				"Погиб! Быстрое возрождение в кибитке (жизней: %d/%d)",
				session.LivesLeft,
				session.MaxLives
			)
			sendBuildFeedback(session.Raider, false, msg)
			syncSessionHud(session, msg)
			local deadCharacter = character
			task.delay(Config.Raid.RespawnDelay, function()
				if
					activeSessions[session.Raider] == session
					and not session.Extracting
					and session.LivesLeft > 0
					and session.Raider.Parent == Players
					and session.Raider.Character == deadCharacter
				then
					session.Raider:LoadCharacter()
				end
			end)
		else
			failRaidSession(
				session.Raider,
				"Потрачены все жизни — лут в ExtractionStash сгорел",
				true
			)
		end
	end))
end

local function bindRaiderLifecycle(session: RaidSession)
	local player = session.Raider
	if player.Character ~= nil then
		task.spawn(bindRaiderCharacter, session, player.Character)
	end
	session.Janitor:Add(player.CharacterAdded:Connect(function(newChar: Model)
		if activeSessions[player] ~= session then
			return
		end
		task.spawn(bindRaiderCharacter, session, newChar)
		if not session.Extracting and session.LivesLeft > 0 then
			applySpawnProtection(newChar)
			task.spawn(function()
				local hrp = newChar:WaitForChild("HumanoidRootPart", 2)
				task.wait()
				if
					hrp ~= nil
					and activeSessions[player] == session
					and not session.Extracting
					and player.Character == newChar
				then
					teleportCharacterToPosition(player, session.RespawnPosition)
					syncSessionHud(session, "Возрождение в рейд-кибитке (защита 2с)")
				end
			end)
		end
	end))
end

local function startSessionTimerLoop(session: RaidSession)
	task.spawn(function()
		while activeSessions[session.Raider] == session and session.Raider.Parent == Players do
			if session.Extracting then
				break
			end
			local elapsed = os.clock() - session.StartTime
			syncSessionHud(session, nil)
			if elapsed >= session.Duration then
				failRaidSession(session.Raider, "Raid timer expired — Extraction Stash lost!", false)
				break
			end
			task.wait(1)
		end
	end)
end

local function createRaidSessionRecord(
	player: Player,
	targetUserId: number,
	targetName: string,
	targetBaseTier: number,
	origin: Vector3,
	isStudioMock: boolean,
	returnPos: Vector3?,
	isSelfRaid: boolean?,
	initialSpentScrap: number?,
	reservedAccessCode: string?,
	raidId: string?
): RaidSession
	local outpostOrigin = origin + Vector3.new(0, 0, Config.Raid.OutpostOffsetZ)
	return {
		Raider = player,
		TargetUserId = targetUserId,
		TargetName = targetName,
		TargetBaseTier = targetBaseTier,
		Origin = origin,
		OutpostOrigin = outpostOrigin,
		IsStudioMock = isStudioMock,
		IsSelfRaid = isSelfRaid == true,
		SavedInventorySnapshot = nil,
		StartTime = os.clock(),
		Duration = RAID_DURATION,
		Pieces = {},
		RaiderPieces = {},
		RaiderOccupiedSockets = {},
		RaiderOccupiedWorldKeys = {},
		OutpostZoneModel = nil,
		OutpostWorkbenchId = nil,
		ExtractionStashContainerId = nil,
		ExtractionStashModel = nil,
		StashExtractPrompt = nil,
		SupplyCrateContainerId = nil,
		SupplyCrateModel = nil,
		ExtractionTerminalModel = nil,
		ExtractionTerminalPrompt = nil,
		ExtractionTerminalIndicator = nil,
		ArenaGroundPart = nil,
		RespawnPosition = outpostOrigin + Vector3.new(-3.2, 4.2, 2.4),
		DroppedContainerIds = {},
		ActiveExplosives = {},
		TcPieceUid = nil,
		TcCaptured = false,
		TcHackActive = false,
		TcHackStartTime = 0,
		TcHackPrompt = nil,
		LivesLeft = Config.Raid.MaxLives,
		MaxLives = Config.Raid.MaxLives,
		LivesSpent = 0,
		RaiderSpentScrapValue = initialSpentScrap or 0,
		DeathPoints = {},
		LastDamagedAt = 0,
		Extracting = false,
		ExtractionCountdownActive = false,
		ExtractionCountdownStart = 0,
		ExtractionTotalDuration = Config.Raid.StashExtractionDuration,
		ExtractionSirenSound = nil,
		ExtractionBeaconPart = nil,
		StashExtracted = false,
		PendingReturnOnRespawn = false,
		ReturnPosition = returnPos,
		RaidId = raidId or HttpService:GenerateGUID(false),
		ReservedAccessCode = reservedAccessCode,
		AlarmTriggered = false,
		Defender = nil,
		DefenderReturnPos = nil,
		DefenderJanitor = nil,
		Janitor = Janitor.new(),
	}
end

local function startRaidSession(session: RaidSession, baseData: BaseData)
	local player = session.Raider
	activeSessions[player] = session
	activeSessionByRaidId[session.RaidId] = session
	if not session.IsSelfRaid and session.TargetUserId > 0 then
		activeSessionByTargetUserId[session.TargetUserId] = session
	end
	player:SetAttribute("InRaid", true)
	player:SetAttribute("InSelfRaid", session.IsSelfRaid)
	spawnRaidTargetBase(session, baseData)
	RaidOutpost.SpawnRaidOutpost(session, getOutpostDeps())
	bindRaiderLifecycle(session)
	teleportCharacterToPosition(player, session.RespawnPosition)
	startSessionTimerLoop(session)
	local startMsg = if session.IsSelfRaid
		then string.format("Self-Raid Test (Tier %d) — No real loot/ammo risk!", session.TargetBaseTier)
		else string.format("Raid started (Tier %d) — Hack or destroy enemy TC!", session.TargetBaseTier)
	syncSessionHud(session, startMsg)
	if not session.IsSelfRaid and session.TargetUserId > 0 then
		triggerActiveRaidAlarm(session)
	end
end

RaidLifecycle.CleanupSession = cleanupSession
RaidLifecycle.RestoreSelfRaidInventory = restoreSelfRaidInventory
RaidLifecycle.FinishSelfRaidReturn = finishSelfRaidReturn
RaidLifecycle.CompleteStudioReturn = completeStudioReturn
RaidLifecycle.FinishRaidSession = finishRaidSession
RaidLifecycle.FailRaidSession = failRaidSession
RaidLifecycle.GetOutpostDeps = getOutpostDeps
RaidLifecycle.BindRaiderCharacter = bindRaiderCharacter
RaidLifecycle.BindRaiderLifecycle = bindRaiderLifecycle
RaidLifecycle.StartSessionTimerLoop = startSessionTimerLoop
RaidLifecycle.CreateRaidSessionRecord = createRaidSessionRecord
RaidLifecycle.StartRaidSession = startRaidSession

return RaidLifecycle
