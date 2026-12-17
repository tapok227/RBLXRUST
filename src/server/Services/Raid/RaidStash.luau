--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BaseService = require(ServerScriptService.Server.Services.BaseService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local LootService = require(ServerScriptService.Server.Services.LootService)
local RaidOutpost = require(ServerScriptService.Server.Services.Raid.RaidOutpost)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local RaidState = require(ServerScriptService.Server.Services.Raid.RaidState)
local RaidDefender = require(ServerScriptService.Server.Services.Raid.RaidDefender)

type ItemBatchEntry = Types.ItemBatchEntry
type RaidSession = RaidState.RaidSession

local getAliveCharacterParts = RaidState.GetAliveCharacterParts
local storageMapToInventory = RaidState.StorageMapToInventory
local syncSessionHud = RaidState.SyncSessionHud
local sendBuildFeedback = RaidState.SendBuildFeedback
local EXTRACTION_SIREN_SOUND_ID = RaidState.EXTRACTION_SIREN_SOUND_ID
local activeSessions = RaidState.ActiveSessions
local teleportInProgress = RaidState.TeleportInProgress

local recordDefenseReport = RaidDefender.RecordDefenseReport

local RaidStash = {}

export type StashDeps = {
	FinishRaidSession: (player: Player, statusText: string?, delayForRespawn: boolean?) -> (),
}

local deps: StashDeps

function RaidStash.Bind(newDeps: StashDeps)
	deps = newDeps
end

local function cancelTcHack(session: RaidSession, reason: string?)
	if not session.TcHackActive then
		return
	end
	session.TcHackActive = false
	if session.TcHackPrompt ~= nil and session.TcHackPrompt.Parent ~= nil and not session.TcCaptured then
		session.TcHackPrompt.Enabled = true
		session.TcHackPrompt.ActionText = string.format("Hack / Capture TC (%ds)", Config.Raid.TcHackDuration)
	end
	if reason ~= nil and #reason > 0 then
		sendBuildFeedback(session.Raider, false, reason)
		syncSessionHud(session, reason)
	else
		syncSessionHud(session, nil)
	end
end

local function markTcCaptured(session: RaidSession, statusText: string)
	if session.TcCaptured then
		return
	end
	session.TcCaptured = true
	session.TcHackActive = false

	if session.TcHackPrompt ~= nil and session.TcHackPrompt.Parent ~= nil then
		session.TcHackPrompt:Destroy()
		session.TcHackPrompt = nil
	end

	if session.TcPieceUid ~= nil then
		local tcRecord = session.Pieces[session.TcPieceUid]
		if tcRecord ~= nil and tcRecord.Model.Parent ~= nil and tcRecord.ContainerId == nil then
			local tcCfg = BuildingConfig.Pieces.tool_cupboard
			local storageSlots = if tcCfg and tcCfg.StorageSlots
				then tcCfg.StorageSlots
				else Config.Upkeep.TcStorageSlots
			local initialSlots = storageMapToInventory(tcRecord.Piece.Storage, storageSlots)
			local regId = LootService.RegisterStorageContainer(
				tcRecord.Model,
				string.format("%s's Tool Cupboard", session.TargetName),
				nil,
				storageSlots,
				initialSlots,
				nil,
				false
			)
			if #regId > 0 then
				tcRecord.ContainerId = regId
			end
		end
	end

	if session.ExtractionTerminalPrompt ~= nil and session.ExtractionTerminalPrompt.Parent ~= nil then
		session.ExtractionTerminalPrompt.ActionText = "Extract Loot (TC Captured)"
	end
	if session.ExtractionTerminalIndicator ~= nil and session.ExtractionTerminalIndicator.Parent ~= nil then
		session.ExtractionTerminalIndicator.Color = Color3.fromRGB(60, 225, 110)
	end

	sendBuildFeedback(session.Raider, true, statusText)
	syncSessionHud(session, statusText)
end

local function startTcHack(session: RaidSession)
	if session.TcCaptured or session.TcHackActive or session.Extracting then
		return
	end
	local tcUid = session.TcPieceUid
	if tcUid == nil then
		markTcCaptured(session, "TC Captured — Extract Available")
		return
	end
	local tcRecord = session.Pieces[tcUid]
	if tcRecord == nil or tcRecord.Model.Parent == nil or tcRecord.Model.PrimaryPart == nil then
		markTcCaptured(session, "TC Captured — Extract Available")
		return
	end

	local _, hrp, humanoid = getAliveCharacterParts(session.Raider)
	if hrp == nil or humanoid == nil then
		return
	end
	local tcPos = tcRecord.Model.PrimaryPart.Position
	if (hrp.Position - tcPos).Magnitude > Config.Raid.TcHackMaxDistance + Types.PING_DISTANCE_TOLERANCE then
		sendBuildFeedback(
			session.Raider,
			false,
			"Подойдите ближе к вражескому TC для взлома"
		)
		return
	end

	session.TcHackActive = true
	session.TcHackStartTime = os.clock()
	if session.TcHackPrompt ~= nil and session.TcHackPrompt.Parent ~= nil then
		session.TcHackPrompt.Enabled = false
	end
	sendBuildFeedback(
		session.Raider,
		true,
		string.format("Взлом TC запущен (%d сек)...", Config.Raid.TcHackDuration)
	)
	syncSessionHud(session, nil)

	local hackStartedAt = session.TcHackStartTime
	task.spawn(function()
		while activeSessions[session.Raider] == session and session.TcHackActive and not session.TcCaptured do
			if session.Extracting then
				cancelTcHack(session, nil)
				break
			end
			if session.LastDamagedAt >= hackStartedAt then
				cancelTcHack(session, "Взлом TC прерван: получен урон")
				break
			end
			local curTc = session.Pieces[tcUid]
			if curTc == nil or curTc.Model.Parent == nil or curTc.Model.PrimaryPart == nil then
				markTcCaptured(session, "Enemy TC Destroyed — Extract Available")
				break
			end
			local _, innerHrp, innerHum = getAliveCharacterParts(session.Raider)
			if innerHrp == nil or innerHum == nil then
				cancelTcHack(session, "Взлом TC прерван: игрок погиб")
				break
			end
			if
				(innerHrp.Position - curTc.Model.PrimaryPart.Position).Magnitude
				> Config.Raid.TcHackMaxDistance + Types.PING_DISTANCE_TOLERANCE
			then
				cancelTcHack(session, "Взлом TC прерван: вы отошли от шкафа")
				break
			end
			local elapsed = os.clock() - hackStartedAt
			if elapsed >= Config.Raid.TcHackDuration then
				markTcCaptured(session, "TC Captured — Extract Available")
				break
			end
			syncSessionHud(session, nil)
			task.wait(0.25)
		end
	end)
end

local function stopExtractionSiren(session: RaidSession)
	if session.ExtractionSirenSound ~= nil then
		if session.ExtractionSirenSound.Parent ~= nil then
			session.ExtractionSirenSound:Stop()
			session.ExtractionSirenSound:Destroy()
		end
		session.ExtractionSirenSound = nil
	end
	if session.ExtractionBeaconPart ~= nil then
		if session.ExtractionBeaconPart.Parent ~= nil then
			session.ExtractionBeaconPart:Destroy()
		end
		session.ExtractionBeaconPart = nil
	end
end

local function cancelStashExtraction(session: RaidSession, reason: string?)
	if not session.ExtractionCountdownActive then
		return
	end
	session.ExtractionCountdownActive = false
	stopExtractionSiren(session)

	if session.ExtractionTerminalPrompt ~= nil and session.ExtractionTerminalPrompt.Parent ~= nil then
		session.ExtractionTerminalPrompt.Enabled = true
	end
	if session.StashExtractPrompt ~= nil and session.StashExtractPrompt.Parent ~= nil then
		session.StashExtractPrompt.Enabled = true
	end
	if session.ExtractionTerminalIndicator ~= nil and session.ExtractionTerminalIndicator.Parent ~= nil then
		session.ExtractionTerminalIndicator.Color = if session.TcCaptured
			then Color3.fromRGB(60, 225, 110)
			else Color3.fromRGB(220, 140, 45)
	end

	if reason ~= nil and #reason > 0 then
		sendBuildFeedback(session.Raider, false, reason)
		syncSessionHud(session, reason)
	else
		syncSessionHud(session, nil)
	end
end

local function completeStashExtraction(session: RaidSession)
	local player = session.Raider
	if activeSessions[player] ~= session or session.Extracting then
		return
	end
	local _, hrp, hum = getAliveCharacterParts(player)
	if hrp == nil or hum == nil then
		cancelStashExtraction(
			session,
			"Экстракция прервана: рейдер погиб! Лут остался в ExtractionStash"
		)
		return
	end
	if
		teleportInProgress[player]
		or DataService.IsTransferLocked(player)
		or SecurityService.IsTeleportLocked(player)
		or SecurityService.IsTransactionLocked(player)
	then
		cancelStashExtraction(session, nil)
		return
	end
	if DataService.GetData(player) == nil or not session.TcCaptured then
		cancelStashExtraction(session, nil)
		return
	end
	if not RaidOutpost.IsRaiderInExtractionZone(session, hrp) then
		cancelStashExtraction(
			session,
			"Экстракция прервана: вы покинули зону RaidOutpostZone!"
		)
		return
	end
	if (os.clock() - session.ExtractionCountdownStart) < (session.ExtractionTotalDuration - 0.05) then
		return
	end

	session.ExtractionCountdownActive = false
	stopExtractionSiren(session)

	local totalCount = 0
	local extractedItems: { ItemBatchEntry } = {}
	local lockOk = SecurityService.RunLocked(player, "RaidExtract", function()
		if activeSessions[player] ~= session or session.Extracting then
			return
		end
		if
			DataService.IsTransferLocked(player)
			or SecurityService.IsTeleportLocked(player)
			or DataService.GetData(player) == nil
			or not session.TcCaptured
		then
			return
		end
		local _, innerHrp, innerHum = getAliveCharacterParts(player)
		if innerHrp == nil or innerHum == nil or not RaidOutpost.IsRaiderInExtractionZone(session, innerHrp) then
			return
		end
		if not session.StashExtracted then
			if session.IsSelfRaid then
				extractedItems, totalCount = RaidOutpost.CollectStashBatch(session)
				session.StashExtracted = true
				if session.ExtractionStashContainerId ~= nil then
					LootService.ClearContainerSlots(session.ExtractionStashContainerId)
				end
			else
				extractedItems, totalCount = RaidOutpost.CollectStashBatch(session)
				if #extractedItems > 0 then
					BaseService.DepositItemsToPlayerBase(player, extractedItems)
				end
				session.StashExtracted = true
				if session.ExtractionStashContainerId ~= nil then
					LootService.ClearContainerSlots(session.ExtractionStashContainerId)
				end
			end
		end
	end)
	if not lockOk or not session.StashExtracted then
		return
	end

	recordDefenseReport(
		session,
		false,
		string.format("%s captured TC and extracted (%d stash items)", player.DisplayName, totalCount)
	)
	deps.FinishRaidSession(
		player,
		string.format("Extracted to PlayerBase! Saved %d items from ExtractionStash", totalCount),
		false
	)
end

local function startStashExtraction(session: RaidSession)
	if session.ExtractionCountdownActive or session.Extracting then
		return
	end
	local totalDuration = Config.Raid.StashExtractionDuration
	session.ExtractionCountdownActive = true
	session.ExtractionCountdownStart = os.clock()
	session.ExtractionTotalDuration = totalDuration

	if session.ExtractionTerminalPrompt ~= nil and session.ExtractionTerminalPrompt.Parent ~= nil then
		session.ExtractionTerminalPrompt.Enabled = false
	end
	if session.StashExtractPrompt ~= nil and session.StashExtractPrompt.Parent ~= nil then
		session.StashExtractPrompt.Enabled = false
	end
	if session.ExtractionTerminalIndicator ~= nil and session.ExtractionTerminalIndicator.Parent ~= nil then
		session.ExtractionTerminalIndicator.Color = Color3.fromRGB(255, 55, 55)
	end

	stopExtractionSiren(session)
	local anchorPart: BasePart? = nil
	if session.ExtractionStashModel ~= nil and session.ExtractionStashModel.PrimaryPart ~= nil then
		anchorPart = session.ExtractionStashModel.PrimaryPart
	elseif session.ExtractionTerminalIndicator ~= nil and session.ExtractionTerminalIndicator.Parent ~= nil then
		anchorPart = session.ExtractionTerminalIndicator
	end
	if anchorPart ~= nil then
		local siren = Instance.new("Sound")
		siren.Name = "ExtractionAlarmSiren"
		siren.SoundId = EXTRACTION_SIREN_SOUND_ID
		siren.Looped = true
		siren.Volume = 0.85
		siren.PlaybackSpeed = 1.15
		siren.RollOffMinDistance = 20
		siren.RollOffMaxDistance = 500
		siren.Parent = anchorPart
		siren:Play()
		session.ExtractionSirenSound = siren

		local beacon = Instance.new("Part")
		beacon.Name = "ExtractionSirenBeacon"
		beacon.Shape = Enum.PartType.Ball
		beacon.Size = Vector3.new(1.5, 1.5, 1.5)
		beacon.CFrame = CFrame.new(anchorPart.Position + Vector3.new(0, 3.8, 0))
		beacon.Anchored = true
		beacon.CanCollide = false
		beacon.CanQuery = false
		beacon.CanTouch = false
		beacon.CastShadow = false
		beacon.Material = Enum.Material.Neon
		beacon.Color = Color3.fromRGB(255, 55, 55)
		beacon.Transparency = 0.1
		beacon.Parent = anchorPart.Parent
		session.ExtractionBeaconPart = beacon
	end

	local startMsg = string.format(
		"Экстракция Stash запущена (%d сек) — сирена активна, оставайтесь в живых!",
		totalDuration
	)
	sendBuildFeedback(session.Raider, true, startMsg)
	syncSessionHud(session, string.format("STASH EXTRACTION: %ds", totalDuration))

	local startedAt = session.ExtractionCountdownStart
	local nextRouteLogAt = startedAt
	local loggedRoutePoints = 0
	task.spawn(function()
		while
			activeSessions[session.Raider] == session
			and session.ExtractionCountdownActive
			and session.ExtractionCountdownStart == startedAt
			and not session.Extracting
		do
			local _, curHrp, curHum = getAliveCharacterParts(session.Raider)
			if curHrp == nil or curHum == nil then
				cancelStashExtraction(
					session,
					"Экстракция прервана: рейдер погиб! Лут остался в ExtractionStash"
				)
				break
			end
			if
				teleportInProgress[session.Raider]
				or DataService.IsTransferLocked(session.Raider)
				or SecurityService.IsTeleportLocked(session.Raider)
			then
				cancelStashExtraction(session, nil)
				break
			end
			if not RaidOutpost.IsRaiderInExtractionZone(session, curHrp) then
				cancelStashExtraction(
					session,
					"Экстракция прервана: вы покинули зону RaidOutpostZone!"
				)
				break
			end

			local now = os.clock()
			if not session.IsSelfRaid and now >= nextRouteLogAt and loggedRoutePoints < 12 then
				nextRouteLogAt = now + Config.Raid.ExtractionRouteLogInterval
				loggedRoutePoints += 1
				local localOffset = curHrp.Position - session.Origin
				table.insert(session.DeathPoints, {
					PosX = localOffset.X,
					PosY = localOffset.Y,
					PosZ = localOffset.Z,
					Cause = "Extraction Route",
					RaiderName = session.Raider.DisplayName,
				})
			end

			if session.ExtractionBeaconPart ~= nil and session.ExtractionBeaconPart.Parent ~= nil then
				local blink = math.floor(now * 4) % 2 == 0
				session.ExtractionBeaconPart.Color = if blink
					then Color3.fromRGB(255, 45, 45)
					else Color3.fromRGB(255, 190, 50)
				session.ExtractionBeaconPart.Transparency = if blink then 0.05 else 0.55
			end

			local elapsed = now - startedAt
			if elapsed >= totalDuration then
				completeStashExtraction(session)
				break
			end
			local remaining = math.max(1, math.ceil(totalDuration - elapsed))
			syncSessionHud(session, string.format("STASH EXTRACTION: %ds", remaining))
			task.wait(0.25)
		end
	end)
end

local function tryExtractFromRaid(player: Player)
	local session = activeSessions[player]
	if session == nil or session.Extracting or session.ExtractionCountdownActive then
		return
	end
	if
		teleportInProgress[player]
		or SecurityService.IsTeleportLocked(player)
		or SecurityService.IsTransactionLocked(player)
	then
		return
	end
	if DataService.GetData(player) == nil then
		return
	end
	local _, hrp = getAliveCharacterParts(player)
	if hrp == nil then
		return
	end
	if not session.TcCaptured then
		sendBuildFeedback(
			player,
			false,
			"Сначала захватите или уничтожьте вражеский TC!"
		)
		return
	end
	if not RaidOutpost.IsRaiderInExtractionZone(session, hrp) then
		sendBuildFeedback(
			player,
			false,
			"Вернитесь к терминалу эвакуации в рейд-кибитке!"
		)
		return
	end

	startStashExtraction(session)
end

local function notifyRaiderDamaged(player: Player)
	local session = activeSessions[player]
	if session == nil then
		return
	end
	session.LastDamagedAt = os.clock()
	cancelTcHack(session, "Взлом TC прерван: получен урон")
end

RaidStash.CancelTcHack = cancelTcHack
RaidStash.MarkTcCaptured = markTcCaptured
RaidStash.StartTcHack = startTcHack
RaidStash.StopExtractionSiren = stopExtractionSiren
RaidStash.CancelStashExtraction = cancelStashExtraction
RaidStash.CompleteStashExtraction = completeStashExtraction
RaidStash.StartStashExtraction = startStashExtraction
RaidStash.TryExtractFromRaid = tryExtractFromRaid
RaidStash.NotifyRaiderDamaged = notifyRaiderDamaged

return RaidStash
