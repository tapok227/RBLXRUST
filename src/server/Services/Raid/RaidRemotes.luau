--!strict
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local TeleportService = game:GetService("TeleportService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseService = require(ServerScriptService.Server.Services.BaseService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local LootService = require(ServerScriptService.Server.Services.LootService)
local RaidIntel = require(ServerScriptService.Server.Services.Raid.RaidIntel)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local RaidState = require(ServerScriptService.Server.Services.Raid.RaidState)
local RaidStash = require(ServerScriptService.Server.Services.Raid.RaidStash)
local RaidLifecycle = require(ServerScriptService.Server.Services.Raid.RaidLifecycle)

local getAliveCharacterParts = RaidState.GetAliveCharacterParts
local sendRaidHud = RaidState.SendRaidHud
local costMapToBatch = RaidState.CostMapToBatch
local sendBuildFeedback = RaidState.SendBuildFeedback
local RAID_DURATION = RaidState.RAID_DURATION
local LIST_COOLDOWN = RaidState.LIST_COOLDOWN
local activeSessions = RaidState.ActiveSessions
local lastListRequest = RaidState.LastListRequest
local teleportInProgress = RaidState.TeleportInProgress
local pendingTeleports = RaidState.PendingTeleports

local startTcHack = RaidStash.StartTcHack
local tryExtractFromRaid = RaidStash.TryExtractFromRaid

local failRaidSession = RaidLifecycle.FailRaidSession

local RaidRemotes = {}

export type RemotesDeps = {
	EnterStudioMockRaid: (player: Player, targetUserId: number, initialSpentScrap: number?) -> boolean,
}

local deps: RemotesDeps

function RaidRemotes.Bind(newDeps: RemotesDeps)
	deps = newDeps
end

local function getTerminalPosition(inst: Instance): Vector3?
	if inst:IsA("Model") then
		return if inst.PrimaryPart then inst.PrimaryPart.Position else inst:GetPivot().Position
	elseif inst:IsA("BasePart") then
		return inst.Position
	end
	return nil
end

local function isNearRaidTerminal(hrp: BasePart): boolean
	local candidates: { Instance } = {}
	local direct = Workspace:FindFirstChild("RaidTerminal")
	if direct ~= nil then
		table.insert(candidates, direct)
	end
	for _, tagged in CollectionService:GetTagged("RaidTerminal") do
		table.insert(candidates, tagged)
	end
	local deep = Workspace:FindFirstChild("RaidTerminal", true)
	if deep ~= nil then
		table.insert(candidates, deep)
	end

	if #candidates == 0 then
		return true
	end

	local maxDist = Types.MAX_RAID_TERMINAL_DISTANCE + Types.PING_DISTANCE_TOLERANCE
	local anyValidPos = false
	for _, inst in candidates do
		local pos = getTerminalPosition(inst)
		if pos ~= nil then
			anyValidPos = true
			if (hrp.Position - pos).Magnitude <= maxDist then
				return true
			end
		end
	end
	return not anyValidPos
end

local function canUseRaidTerminal(player: Player): boolean
	if Workspace:GetAttribute("RaidServerMode") == true or activeSessions[player] ~= nil then
		return false
	end
	if RunService:IsStudio() then
		return true
	end
	return game.PlaceId == Config.Places.PlayerBase or game.PlaceId == Config.Places.MainMap
end

local function formatCostRequirementText(costMap: { [string]: number }): string
	local parts: { string } = {}
	for itemId, amount in costMap do
		if amount > 0 then
			local itemCfg = Items[itemId]
			table.insert(parts, string.format("%d %s", amount, if itemCfg ~= nil then itemCfg.Name else itemId))
		end
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

local function onRaidListRequest(player: Player, tierAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.RaidListRequest) then
		return
	end
	if not canUseRaidTerminal(player) then
		return
	end
	if DataService.IsTeleporting(player) or SecurityService.IsTransactionLocked(player) then
		return
	end
	if DataService.GetData(player) == nil then
		return
	end
	local _, hrp = getAliveCharacterParts(player)
	if hrp == nil or not isNearRaidTerminal(hrp) then
		return
	end

	local now = os.clock()
	local prev = lastListRequest[player]
	if prev ~= nil and (now - prev) < LIST_COOLDOWN then
		return
	end
	lastListRequest[player] = now

	local requestedTier = if SecurityService.IsValidInteger(tierAny, 1, 3)
		then math.floor(tierAny :: number)
		else math.clamp(BaseService.GetPlayerBaseTier(player), 1, 3)
	local pool = RaidIntel.GetIntelPool(player, requestedTier)
	if player.Parent == Players then
		Net.GetEvent(Net.Events.RaidListSync):FireClient(player, pool)
	end
end

local function onRaidRefreshRequest(player: Player, tierAny: any, paidAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.RaidRefreshRequest) then
		return
	end
	if not canUseRaidTerminal(player) then
		return
	end
	if DataService.IsTeleporting(player) or SecurityService.IsTransactionLocked(player) then
		return
	end
	if DataService.GetData(player) == nil then
		return
	end
	local _, hrp = getAliveCharacterParts(player)
	if hrp == nil or not isNearRaidTerminal(hrp) then
		return
	end

	local requestedTier = if SecurityService.IsValidInteger(tierAny, 1, 3)
		then math.floor(tierAny :: number)
		else math.clamp(BaseService.GetPlayerBaseTier(player), 1, 3)
	local isPaid = (paidAny == true)
	local ok, msg, pool = RaidIntel.RefreshIntelPool(player, requestedTier, isPaid)
	sendBuildFeedback(player, ok, msg)
	if pool ~= nil and player.Parent == Players then
		Net.GetEvent(Net.Events.RaidListSync):FireClient(player, pool)
	end
end

local function onStartRaidRequest(player: Player, targetUserIdAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.StartRaidRequest) then
		return
	end
	if not canUseRaidTerminal(player) then
		return
	end
	if activeSessions[player] ~= nil or teleportInProgress[player] or SecurityService.IsTeleportLocked(player) then
		return
	end
	if DataService.GetData(player) == nil then
		return
	end
	if not SecurityService.IsValidInteger(targetUserIdAny) then
		return
	end

	local _, hrp = getAliveCharacterParts(player)
	if hrp == nil or not isNearRaidTerminal(hrp) then
		return
	end

	local targetUserId = math.floor(targetUserIdAny :: number)
	if targetUserId == player.UserId then
		return
	end
	local presetTier = DataService.GetPresetTier(targetUserId)
	if targetUserId <= 0 and presetTier == nil then
		return
	end

	local targetName = RaidIntel.ResolveTargetName(targetUserId)
	local targetBaseTier = RaidIntel.ResolveTargetTier(targetUserId)
	local attackerBaseTier = BaseService.GetPlayerBaseTier(player)
	if attackerBaseTier < targetBaseTier then
		local msg = string.format(
			"Для рейда на базу Tier %d требуется собственная база Tier %d (сейчас Tier %d)",
			targetBaseTier,
			targetBaseTier,
			attackerBaseTier
		)
		Net.GetEvent(Net.Events.BuildFeedback):FireClient(player, {
			Success = false,
			Message = msg,
			BaseTier = attackerBaseTier,
		})
		sendRaidHud(player, {
			Active = false,
			TargetName = targetName,
			TargetBaseTier = targetBaseTier,
			TimeLeft = 0,
			StatusText = msg,
		})
		return
	end

	local tierCfg = Config.Raid.Tiers[targetBaseTier]
	local launchCostMap = if tierCfg ~= nil then tierCfg.LaunchCost else {}
	local launchCostBatch = costMapToBatch(launchCostMap)
	local paidLaunchCost = false

	SecurityService.RunLocked(player, "StartRaid", function()
		if activeSessions[player] ~= nil or teleportInProgress[player] or DataService.GetData(player) == nil then
			return
		end
		if #launchCostBatch > 0 then
			if not InventoryService.HasItems(player, launchCostBatch) then
				local reqText = formatCostRequirementText(launchCostMap)
				local msg = string.format(
					"Недостаточно ресурсов для запуска рейда Tier %d (%s)",
					targetBaseTier,
					reqText
				)
				sendBuildFeedback(player, false, msg)
				sendRaidHud(player, {
					Active = false,
					TargetName = targetName,
					TargetBaseTier = targetBaseTier,
					TimeLeft = 0,
					StatusText = msg,
				})
				return
			end
			if not InventoryService.RemoveItems(player, launchCostBatch) then
				sendBuildFeedback(
					player,
					false,
					"Не удалось списать стоимость запуска рейда"
				)
				return
			end
		end
		paidLaunchCost = true
	end)

	if not paidLaunchCost then
		return
	end

	local launchScrapValue = if launchCostMap.scrap ~= nil then math.floor(launchCostMap.scrap) else 0
	teleportInProgress[player] = true
	SecurityService.SetTeleportLock(player, true)
	LootService.CloseContainerForPlayer(player, true)
	BaseService.ClearSessionGhosts(player)

	if RunService:IsStudio() then
		DataService.ReleaseForTeleport(player)
		DataService.RestoreAfterFailedTeleport(player)
		teleportInProgress[player] = nil
		SecurityService.SetTeleportLock(player, false)

		if player.Parent == Players and DataService.GetData(player) ~= nil then
			local entered = deps.EnterStudioMockRaid(player, targetUserId, launchScrapValue)
			if not entered and #launchCostBatch > 0 then
				InventoryService.AddItems(player, launchCostBatch)
			end
		elseif #launchCostBatch > 0 then
			InventoryService.AddItems(player, launchCostBatch)
		end
		return
	end

	task.spawn(function()
		sendRaidHud(player, {
			Active = true,
			TargetName = targetName,
			TargetBaseTier = targetBaseTier,
			TimeLeft = RAID_DURATION,
			StatusText = "Reserving raid server...",
		})

		local released = DataService.ReleaseForTeleport(player)
		if not released then
			warn(string.format("[RaidService] Failed to release profile before raid for %s", player.Name))
			DataService.RestoreAfterFailedTeleport(player)
			if #launchCostBatch > 0 then
				InventoryService.AddItems(player, launchCostBatch)
			end
			teleportInProgress[player] = nil
			SecurityService.SetTeleportLock(player, false)
			sendRaidHud(player, {
				Active = false,
				TargetName = targetName,
				TargetBaseTier = targetBaseTier,
				TimeLeft = 0,
				StatusText = "Raid failed: save timeout",
			})
			return
		end

		if player.Parent ~= Players then
			teleportInProgress[player] = nil
			SecurityService.SetTeleportLock(player, false)
			return
		end

		local okReserve, accessCode = pcall(function()
			return TeleportService:ReserveServer(Config.Places.PlayerBase)
		end)
		if not okReserve or type(accessCode) ~= "string" or #accessCode == 0 then
			warn(string.format("[RaidService] ReserveServer failed for %s: %s", player.Name, tostring(accessCode)))
			DataService.RestoreAfterFailedTeleport(player)
			if #launchCostBatch > 0 then
				InventoryService.AddItems(player, launchCostBatch)
			end
			teleportInProgress[player] = nil
			SecurityService.SetTeleportLock(player, false)
			sendRaidHud(player, {
				Active = false,
				TargetName = targetName,
				TargetBaseTier = targetBaseTier,
				TimeLeft = 0,
				StatusText = "Raid failed: server reservation error",
			})
			return
		end

		local teleportData = {
			Mode = "Raid",
			TargetUserId = targetUserId,
			TargetBaseTier = targetBaseTier,
			RaiderUserId = player.UserId,
			TargetName = targetName,
			LaunchScrapValue = launchScrapValue,
			ReservedAccessCode = accessCode,
		}
		local options = Instance.new("TeleportOptions")
		options.ReservedServerAccessCode = accessCode
		options:SetTeleportData(teleportData)

		pendingTeleports[player] = {
			TargetPlaceId = Config.Places.PlayerBase,
			Options = options,
			IsReturningToMap = false,
			TargetName = targetName,
			LaunchCostBatch = launchCostBatch,
		}

		local okTp, errTp = pcall(function()
			TeleportService:TeleportAsync(Config.Places.PlayerBase, { player }, options)
		end)
		if not okTp then
			warn(string.format("[RaidService] TeleportAsync failed for %s: %s", player.Name, tostring(errTp)))
			pendingTeleports[player] = nil
			teleportInProgress[player] = nil
			SecurityService.SetTeleportLock(player, false)
			DataService.RestoreAfterFailedTeleport(player)
			if #launchCostBatch > 0 then
				InventoryService.AddItems(player, launchCostBatch)
			end
			sendRaidHud(player, {
				Active = false,
				TargetName = targetName,
				TargetBaseTier = targetBaseTier,
				TimeLeft = 0,
				StatusText = "Raid failed: teleport error",
			})
		end
	end)
end

local function onRaidExtractRequest(player: Player)
	if not SecurityService.CheckRateLimit(player, Net.Events.RaidExtractRequest) then
		return
	end
	tryExtractFromRaid(player)
end

local function onRaidTcHackRequest(player: Player)
	if not SecurityService.CheckRateLimit(player, Net.Events.RaidTcHackRequest) then
		return
	end
	local session = activeSessions[player]
	if session == nil or session.Extracting then
		return
	end
	startTcHack(session)
end

local function onRaidAbandonRequest(player: Player)
	if not SecurityService.CheckRateLimit(player, Net.Events.RaidAbandonRequest) then
		return
	end
	local session = activeSessions[player]
	if session == nil or session.Extracting then
		return
	end
	failRaidSession(player, "Raid abandoned — Extraction Stash lost", false)
end

local function onTeleportInitFailed(
	player: Player,
	teleportResult: Enum.TeleportResult,
	errorMessage: string,
	_placeId: number,
	_teleportOptions: TeleportOptions
)
	local pending = pendingTeleports[player]
	if pending == nil then
		return
	end
	pendingTeleports[player] = nil
	teleportInProgress[player] = nil
	SecurityService.SetTeleportLock(player, false)
	warn(
		string.format(
			"[RaidService] TeleportInitFailed for %s (%s): %s",
			player.Name,
			tostring(teleportResult),
			errorMessage
		)
	)
	DataService.RestoreAfterFailedTeleport(player)
	if not pending.IsReturningToMap and pending.LaunchCostBatch ~= nil and #pending.LaunchCostBatch > 0 then
		InventoryService.AddItems(player, pending.LaunchCostBatch)
	end

	local session = activeSessions[player]
	if pending.IsReturningToMap and session ~= nil then
		session.Extracting = false
	elseif pending.IsDefenderTeleport then
		player:SetAttribute("DefendingRaid", false)
		sendBuildFeedback(player, false, string.format("Teleport failed: %s", errorMessage))
	else
		sendRaidHud(player, {
			Active = false,
			TargetName = pending.TargetName,
			TimeLeft = 0,
			StatusText = string.format("Teleport failed: %s", errorMessage),
		})
	end
end

RaidRemotes.GetTerminalPosition = getTerminalPosition
RaidRemotes.IsNearRaidTerminal = isNearRaidTerminal
RaidRemotes.CanUseRaidTerminal = canUseRaidTerminal
RaidRemotes.FormatCostRequirementText = formatCostRequirementText
RaidRemotes.OnRaidListRequest = onRaidListRequest
RaidRemotes.OnRaidRefreshRequest = onRaidRefreshRequest
RaidRemotes.OnStartRaidRequest = onStartRaidRequest
RaidRemotes.OnRaidExtractRequest = onRaidExtractRequest
RaidRemotes.OnRaidTcHackRequest = onRaidTcHackRequest
RaidRemotes.OnRaidAbandonRequest = onRaidAbandonRequest
RaidRemotes.OnTeleportInitFailed = onTeleportInitFailed

return RaidRemotes
