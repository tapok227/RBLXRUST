--!strict
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Janitor = require(ReplicatedStorage.Shared.Janitor)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseService = require(ServerScriptService.Server.Services.BaseService)
local CraftingService = require(ServerScriptService.Server.Services.CraftingService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local LootService = require(ServerScriptService.Server.Services.LootService)
local RaidOutpost = require(ServerScriptService.Server.Services.Raid.RaidOutpost)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local RaidState = require(ServerScriptService.Server.Services.Raid.RaidState)

type ItemBatchEntry = Types.ItemBatchEntry
type RaidDefenseReport = Types.RaidDefenseReport
type DeathGhostPoint = Types.DeathGhostPoint
type DefenseLogEntry = Types.DefenseLogEntry
type RaidSession = RaidState.RaidSession
type PendingDefenseAlarm = RaidState.PendingDefenseAlarm

local getAliveCharacterParts = RaidState.GetAliveCharacterParts
local sendBuildFeedback = RaidState.SendBuildFeedback
local teleportCharacterToPosition = RaidState.TeleportCharacterToPosition
local applySpawnProtection = RaidState.ApplySpawnProtection
local getDefaultSpawnPosition = RaidState.GetDefaultSpawnPosition
local RAID_ALARM_TOPIC = RaidState.RAID_ALARM_TOPIC
local activeSessions = RaidState.ActiveSessions
local activeSessionByRaidId = RaidState.ActiveSessionByRaidId
local activeSessionByTargetUserId = RaidState.ActiveSessionByTargetUserId
local pendingDefenseAlarms = RaidState.PendingDefenseAlarms
local teleportInProgress = RaidState.TeleportInProgress
local pendingTeleports = RaidState.PendingTeleports

local RaidDefender = {}

local function deliverDefenseReports(player: Player)
	if player.Parent ~= Players or DataService.GetData(player) == nil then
		return
	end
	local reports = DataService.ConsumeDefenseReports(player)
	for _, report in reports do
		local rewardScrap = if type(report.RewardScrap) == "number" and report.RewardScrap > 0
			then math.floor(report.RewardScrap)
			else 0
		if rewardScrap > 0 then
			BaseService.DepositScrapToToolCupboard(player, rewardScrap)
		end

		if report.BonusItems ~= nil then
			local batch: { ItemBatchEntry } = {}
			for itemId, count in report.BonusItems do
				if count > 0 and not (itemId == "scrap" and rewardScrap > 0) then
					table.insert(batch, { Id = itemId, Count = count })
				end
			end
			if #batch > 0 then
				BaseService.DepositItemsToPlayerBase(player, batch)
			end
		end

		local logEntry: DefenseLogEntry = {
			Id = string.format("def_%d_%d", report.Timestamp, math.random(1000, 9999)),
			RaiderUserId = report.RaiderUserId or 0,
			RaiderName = report.RaiderName,
			TargetTier = report.TargetTier,
			Defended = report.Defended,
			LivesSpent = report.LivesSpent or 0,
			MaxLives = report.MaxLives or Config.Raid.MaxLives,
			RewardScrap = rewardScrap,
			Timestamp = report.Timestamp,
			GhostsShown = false,
			DeathPoints = report.DeathPoints or {},
			Summary = report.Summary,
		}
		DataService.AppendDefenseLog(player, logEntry)
		Net.GetEvent(Net.Events.RaidReportNotify):FireClient(player, report)
	end

	if
		#reports > 0
		and (BaseService.IsBaseMode() or RunService:IsStudio())
		and player:GetAttribute("InRaid") ~= true
	then
		BaseService.SpawnSessionDeathGhosts(player)
	end
end

local function recordDefenseReport(session: RaidSession, defended: boolean, summaryText: string)
	if session.IsSelfRaid or session.TargetUserId <= 0 then
		return
	end
	local tierCfg = Config.Raid.Tiers[session.TargetBaseTier]
	local bonus = if defended and tierCfg ~= nil then tierCfg.DefenseBonus else nil
	local rewardScrap = 0
	local mergedBonus: { [string]: number }? = nil
	if defended then
		local ratioReward = math.floor(session.RaiderSpentScrapValue * Config.Raid.DefenseRewardRatio + 0.5)
		local bonusScrap = if bonus ~= nil then bonus.scrap else nil
		local tierScrap = if bonusScrap ~= nil then bonusScrap else 0
		rewardScrap = math.max(tierScrap, ratioReward)

		if bonus ~= nil then
			local copy: { [string]: number } = {}
			for itemId, count in bonus do
				if count > 0 then
					copy[itemId] = count
				end
			end
			mergedBonus = copy
		end

		if not session.StashExtracted then
			local stashBatch, stashTotal = RaidOutpost.CollectStashBatch(session)
			if stashTotal > 0 then
				local targetBonus = mergedBonus or {}
				for _, entry in stashBatch do
					if entry.Count > 0 then
						if entry.Id == "scrap" then
							rewardScrap += entry.Count
						else
							targetBonus[entry.Id] = (targetBonus[entry.Id] or 0) + entry.Count
						end
					end
				end
				mergedBonus = targetBonus
			end
		end
	end
	local deathPointsCopy: { DeathGhostPoint } = {}
	for _, pt in session.DeathPoints do
		table.insert(deathPointsCopy, {
			PosX = pt.PosX,
			PosY = pt.PosY,
			PosZ = pt.PosZ,
			Cause = pt.Cause,
			RaiderName = pt.RaiderName,
		})
	end
	local report: RaidDefenseReport = {
		RaiderUserId = session.Raider.UserId,
		RaiderName = session.Raider.DisplayName,
		TargetTier = session.TargetBaseTier,
		Defended = defended,
		LivesSpent = session.LivesSpent,
		MaxLives = session.MaxLives,
		RewardScrap = rewardScrap,
		DeathPoints = deathPointsCopy,
		Timestamp = os.time(),
		BonusItems = mergedBonus,
		Summary = summaryText,
	}
	DataService.RecordRaidDefenseReport(session.TargetUserId, report)
	local onlineDefender = Players:GetPlayerByUserId(session.TargetUserId)
	if onlineDefender ~= nil and onlineDefender ~= session.Raider then
		deliverDefenseReports(onlineDefender)
	end
end

local function findSafeTcSpawnPosition(session: RaidSession): Vector3
	if session.TcPieceUid ~= nil then
		local tcRecord = session.Pieces[session.TcPieceUid]
		if tcRecord ~= nil and tcRecord.Model.Parent ~= nil then
			local tcPos = if tcRecord.Model.PrimaryPart ~= nil
				then tcRecord.Model.PrimaryPart.Position
				else tcRecord.Model:GetPivot().Position
			return tcPos + Vector3.new(0, 4.0, 0)
		end
	end
	return session.Origin + Vector3.new(0, 5.0, 0)
end

local function grantDefenderCombatKit(session: RaidSession, defender: Player)
	if DataService.GetData(defender) == nil then
		return
	end
	local snapshot = InventoryService.GetSnapshot(defender)
	local owned: { [string]: number } = {}
	for i = 1, Types.INVENTORY_SIZE do
		local slot = snapshot[i]
		if slot ~= nil and slot.Count > 0 then
			owned[slot.Id] = (owned[slot.Id] or 0) + slot.Count
		end
	end

	local hasWeapon = (owned.pipe_pistol or 0) > 0 or (owned.hunting_bow or 0) > 0
	local addedFromTc: { [string]: number } = {}
	local kitBatch: { ItemBatchEntry } = {}

	if session.TcPieceUid ~= nil then
		local tcRecord = session.Pieces[session.TcPieceUid]
		if tcRecord ~= nil and tcRecord.ContainerId == nil and type(tcRecord.Piece.Storage) == "table" then
			local desiredMax: { [string]: number } = {
				pipe_pistol = if hasWeapon then 0 else 1,
				pistol_ammo = 32,
				bandage = 3,
			}
			for key, slot in tcRecord.Piece.Storage do
				local wantMax = desiredMax[slot.Id]
				if wantMax ~= nil and wantMax > 0 and slot.Count > 0 then
					local cur = (owned[slot.Id] or 0) + (addedFromTc[slot.Id] or 0)
					if cur < wantMax then
						local take = math.min(slot.Count, wantMax - cur)
						if take > 0 then
							slot.Count -= take
							if slot.Count <= 0 then
								tcRecord.Piece.Storage[key] = nil
							end
							addedFromTc[slot.Id] = (addedFromTc[slot.Id] or 0) + take
							table.insert(kitBatch, { Id = slot.Id, Count = take })
							if slot.Id == "pipe_pistol" then
								hasWeapon = true
							end
						end
					end
				end
			end
		end
	end

	for _, fallback in Config.Raid.ActiveDefenseFallbackKit do
		if fallback.Id == "pipe_pistol" and hasWeapon then
			continue
		end
		local cur = (owned[fallback.Id] or 0) + (addedFromTc[fallback.Id] or 0)
		if cur < fallback.Count then
			table.insert(kitBatch, { Id = fallback.Id, Count = fallback.Count - cur })
		end
	end

	if #kitBatch > 0 then
		InventoryService.AddItems(defender, kitBatch)
	end
end

local function attachDefenderToSession(session: RaidSession, defender: Player)
	if defender.Parent ~= Players or session.Extracting then
		return
	end
	if session.Defender ~= nil and session.Defender ~= defender then
		return
	end
	if session.DefenderJanitor ~= nil then
		session.DefenderJanitor:Destroy()
	end

	local defJanitor = Janitor.new()
	session.Defender = defender
	session.DefenderJanitor = defJanitor
	defender:SetAttribute("DefendingRaid", true)

	local function spawnAtTc(charModel: Model)
		if session.Defender ~= defender or session.Extracting then
			return
		end
		local safePos = findSafeTcSpawnPosition(session)
		applySpawnProtection(charModel)
		task.spawn(function()
			local hrp = charModel:WaitForChild("HumanoidRootPart", 2)
			task.wait()
			if
				hrp ~= nil
				and session.Defender == defender
				and not session.Extracting
				and defender.Character == charModel
			then
				teleportCharacterToPosition(defender, safePos)
			end
		end)
	end

	if defender.Character ~= nil then
		spawnAtTc(defender.Character)
	end
	defJanitor:Add(defender.CharacterAdded:Connect(function(newChar: Model)
		spawnAtTc(newChar)
	end))

	grantDefenderCombatKit(session, defender)
	sendBuildFeedback(
		defender,
		true,
		"Вы прибыли к TC на оборону базы! Боекомплект выдан."
	)
	Net.GetEvent(Net.Events.RaidAlarmNotify):FireClient(defender, {
		Phase = "Active",
		RaidId = session.RaidId,
		RaiderName = session.Raider.DisplayName,
		TargetName = session.TargetName,
		TargetBaseTier = session.TargetBaseTier,
	})
end

local function returnDefenderAfterRaid(session: RaidSession, statusText: string?)
	local defender = session.Defender
	if defender == nil then
		return
	end
	session.Defender = nil
	if session.DefenderJanitor ~= nil then
		session.DefenderJanitor:Destroy()
		session.DefenderJanitor = nil
	end
	if defender.Parent ~= Players then
		return
	end

	defender:SetAttribute("DefendingRaid", false)
	Net.GetEvent(Net.Events.RaidAlarmNotify):FireClient(defender, {
		Phase = "Ended",
		RaidId = session.RaidId,
		StatusText = statusText or "Рейд завершён",
	})

	if session.IsStudioMock then
		local retPos = session.DefenderReturnPos or getDefaultSpawnPosition()
		teleportCharacterToPosition(defender, retPos)
		sendBuildFeedback(
			defender,
			true,
			statusText or "Оборона завершена — возврат на позицию"
		)
		return
	end

	if teleportInProgress[defender] then
		return
	end
	teleportInProgress[defender] = true
	SecurityService.SetTeleportLock(defender, true)

	local released = DataService.ReleaseForTeleport(defender)
	if not released then
		DataService.RestoreAfterFailedTeleport(defender)
		teleportInProgress[defender] = nil
		SecurityService.SetTeleportLock(defender, false)
		return
	end
	if defender.Parent ~= Players then
		teleportInProgress[defender] = nil
		SecurityService.SetTeleportLock(defender, false)
		return
	end

	local options = Instance.new("TeleportOptions")
	options:SetTeleportData({
		FromPlaceId = game.PlaceId,
		OwnerUserId = defender.UserId,
		Mode = "Base",
	})
	pendingTeleports[defender] = {
		TargetPlaceId = Config.Places.PlayerBase,
		Options = options,
		IsReturningToMap = true,
		IsDefenderTeleport = true,
		TargetName = session.TargetName,
	}
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(Config.Places.PlayerBase, { defender }, options)
	end)
	if not ok then
		warn(string.format("[RaidService] Defender return teleport error for %s: %s", defender.Name, tostring(err)))
		pendingTeleports[defender] = nil
		teleportInProgress[defender] = nil
		SecurityService.SetTeleportLock(defender, false)
		DataService.RestoreAfterFailedTeleport(defender)
	end
end

local function dispatchAlarmToOnlinePlayer(player: Player, payload: { [string]: any })
	if player.Parent ~= Players or DataService.GetData(player) == nil then
		return
	end
	if
		player:GetAttribute("InRaid") == true
		or player:GetAttribute("InSelfRaid") == true
		or player:GetAttribute("DefendingRaid") == true
		or activeSessions[player] ~= nil
		or pendingDefenseAlarms[player] ~= nil
	then
		return
	end

	local raidId = if type(payload.RaidId) == "string" then payload.RaidId else ""
	local targetUserId = if type(payload.TargetUserId) == "number" then math.floor(payload.TargetUserId) else 0
	if #raidId == 0 or targetUserId ~= player.UserId then
		return
	end

	local acceptDur = Config.Raid.ActiveDefensePromptDuration
	local alarm: PendingDefenseAlarm = {
		RaidId = raidId,
		TargetUserId = targetUserId,
		TargetName = if type(payload.TargetName) == "string" then payload.TargetName else player.DisplayName,
		RaiderName = if type(payload.RaiderName) == "string" then payload.RaiderName else "Raider",
		TargetBaseTier = if type(payload.TargetBaseTier) == "number" then payload.TargetBaseTier else 1,
		ReservedAccessCode = if type(payload.ReservedAccessCode) == "string" then payload.ReservedAccessCode else "",
		IsStudioMock = payload.IsStudioMock == true,
		PromptExpiresAt = os.clock() + acceptDur,
		Accepted = false,
		PrepEndsAt = 0,
	}
	pendingDefenseAlarms[player] = alarm

	Net.GetEvent(Net.Events.RaidAlarmNotify):FireClient(player, {
		Phase = "Prompt",
		RaidId = alarm.RaidId,
		RaiderName = alarm.RaiderName,
		TargetName = alarm.TargetName,
		TargetBaseTier = alarm.TargetBaseTier,
		AcceptDuration = acceptDur,
		PrepDuration = Config.Raid.ActiveDefensePrepDuration,
	})

	task.delay(acceptDur + 0.5, function()
		local cur = pendingDefenseAlarms[player]
		if cur == alarm and not cur.Accepted then
			pendingDefenseAlarms[player] = nil
		end
	end)
end

local function triggerActiveRaidAlarm(session: RaidSession)
	if session.AlarmTriggered or session.IsSelfRaid or session.TargetUserId <= 0 then
		return
	end
	session.AlarmTriggered = true

	local payload = {
		RaidId = session.RaidId,
		TargetUserId = session.TargetUserId,
		TargetName = session.TargetName,
		RaiderName = session.Raider.DisplayName,
		TargetBaseTier = session.TargetBaseTier,
		ReservedAccessCode = session.ReservedAccessCode or "",
		IsStudioMock = session.IsStudioMock,
	}

	local localOwner = Players:GetPlayerByUserId(session.TargetUserId)
	if localOwner ~= nil and localOwner ~= session.Raider then
		dispatchAlarmToOnlinePlayer(localOwner, payload)
	end

	if not session.IsStudioMock and not RunService:IsStudio() then
		task.spawn(function()
			local ok, err = pcall(function()
				MessagingService:PublishAsync(RAID_ALARM_TOPIC, payload)
			end)
			if not ok then
				warn(string.format("[RaidService] MessagingService PublishAsync failed: %s", tostring(err)))
			end
		end)
	end
end

local function onRaidAlarmResponse(player: Player, acceptedAny: any, raidIdAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.RaidAlarmResponse) then
		return
	end
	if typeof(acceptedAny) ~= "boolean" then
		return
	end
	local alarm = pendingDefenseAlarms[player]
	if alarm == nil or alarm.Accepted then
		return
	end
	if typeof(raidIdAny) == "string" and #raidIdAny > 0 and raidIdAny ~= alarm.RaidId then
		return
	end
	if not acceptedAny or os.clock() > alarm.PromptExpiresAt then
		pendingDefenseAlarms[player] = nil
		return
	end
	if teleportInProgress[player] or DataService.IsTeleporting(player) or SecurityService.IsTeleportLocked(player) then
		pendingDefenseAlarms[player] = nil
		return
	end

	alarm.Accepted = true
	local prepDuration = Config.Raid.ActiveDefensePrepDuration
	alarm.PrepEndsAt = os.clock() + prepDuration

	CraftingService.CancelCraftForPlayer(player, true, false)
	LootService.CloseContainerForPlayer(player, true)

	Net.GetEvent(Net.Events.RaidAlarmNotify):FireClient(player, {
		Phase = "Prep",
		RaidId = alarm.RaidId,
		RaiderName = alarm.RaiderName,
		TargetName = alarm.TargetName,
		TargetBaseTier = alarm.TargetBaseTier,
		PrepDuration = prepDuration,
	})

	task.delay(prepDuration, function()
		if pendingDefenseAlarms[player] ~= alarm then
			return
		end
		pendingDefenseAlarms[player] = nil
		if player.Parent ~= Players or DataService.GetData(player) == nil then
			return
		end

		local localSession = activeSessionByRaidId[alarm.RaidId] or activeSessionByTargetUserId[alarm.TargetUserId]
		if localSession ~= nil and not localSession.Extracting then
			local _, hrp, _ = getAliveCharacterParts(player)
			if hrp ~= nil then
				localSession.DefenderReturnPos = hrp.Position + Vector3.new(0, 1, 0)
			else
				localSession.DefenderReturnPos = getDefaultSpawnPosition()
			end
			attachDefenderToSession(localSession, player)
			return
		end

		if #alarm.ReservedAccessCode == 0 or alarm.IsStudioMock then
			sendBuildFeedback(player, false, "Рейд-сессия уже завершилась")
			Net.GetEvent(Net.Events.RaidAlarmNotify):FireClient(player, {
				Phase = "Ended",
				RaidId = alarm.RaidId,
				StatusText = "Рейд завершён",
			})
			return
		end

		if teleportInProgress[player] then
			return
		end
		teleportInProgress[player] = true
		SecurityService.SetTeleportLock(player, true)

		local released = DataService.ReleaseForTeleport(player)
		if not released then
			DataService.RestoreAfterFailedTeleport(player)
			teleportInProgress[player] = nil
			SecurityService.SetTeleportLock(player, false)
			sendBuildFeedback(
				player,
				false,
				"Не удалось подготовить телепорт на оборону"
			)
			return
		end
		if player.Parent ~= Players then
			teleportInProgress[player] = nil
			SecurityService.SetTeleportLock(player, false)
			return
		end

		local options = Instance.new("TeleportOptions")
		options.ReservedServerAccessCode = alarm.ReservedAccessCode
		options:SetTeleportData({
			Mode = "RaidDefense",
			RaidId = alarm.RaidId,
			TargetUserId = alarm.TargetUserId,
			ReturnPlaceId = game.PlaceId,
		})
		pendingTeleports[player] = {
			TargetPlaceId = Config.Places.PlayerBase,
			Options = options,
			IsReturningToMap = false,
			IsDefenderTeleport = true,
			TargetName = alarm.TargetName,
		}
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(Config.Places.PlayerBase, { player }, options)
		end)
		if not ok then
			warn(string.format("[RaidService] Defense TeleportAsync failed for %s: %s", player.Name, tostring(err)))
			pendingTeleports[player] = nil
			teleportInProgress[player] = nil
			SecurityService.SetTeleportLock(player, false)
			DataService.RestoreAfterFailedTeleport(player)
			sendBuildFeedback(player, false, "Ошибка телепортации к защите базы")
		end
	end)
end

RaidDefender.DeliverDefenseReports = deliverDefenseReports
RaidDefender.RecordDefenseReport = recordDefenseReport
RaidDefender.FindSafeTcSpawnPosition = findSafeTcSpawnPosition
RaidDefender.GrantDefenderCombatKit = grantDefenderCombatKit
RaidDefender.AttachDefenderToSession = attachDefenderToSession
RaidDefender.ReturnDefenderAfterRaid = returnDefenderAfterRaid
RaidDefender.DispatchAlarmToOnlinePlayer = dispatchAlarmToOnlinePlayer
RaidDefender.TriggerActiveRaidAlarm = triggerActiveRaidAlarm
RaidDefender.OnRaidAlarmResponse = onRaidAlarmResponse

return RaidDefender
