--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Janitor = require(ReplicatedStorage.Shared.Janitor)
local Net = require(ReplicatedStorage.Shared.Net)
local RaidOutpost = require(ServerScriptService.Server.Services.Raid.RaidOutpost)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)

type Slot = Types.Slot
type Inventory = Types.Inventory
type ItemBatchEntry = Types.ItemBatchEntry
type SavedBuildPiece = Types.SavedBuildPiece
type RaidHudState = Types.RaidHudState
type DeathGhostPoint = Types.DeathGhostPoint

local RaidState = {}

export type RaidPieceRecord = {
	Piece: SavedBuildPiece,
	Model: Model,
	ContainerId: string?,
	MaxHp: number,
}

export type RaiderPieceRecord = {
	Owner: Player,
	Piece: SavedBuildPiece,
	Model: Model,
	CFrame: CFrame,
}

export type ActiveExplosiveRecord = {
	Part: Part,
	Label: TextLabel?,
	CancelFlag: boolean,
	DetonateAt: number,
}

export type RaidSession = {
	Raider: Player,
	TargetUserId: number,
	TargetName: string,
	TargetBaseTier: number,
	Origin: Vector3,
	OutpostOrigin: Vector3,
	IsStudioMock: boolean,
	IsSelfRaid: boolean,
	SavedInventorySnapshot: Inventory?,
	StartTime: number,
	Duration: number,
	Pieces: { [string]: RaidPieceRecord },
	RaiderPieces: { [string]: RaiderPieceRecord },
	RaiderOccupiedSockets: { [string]: { [string]: string } },
	RaiderOccupiedWorldKeys: { [string]: string },
	OutpostZoneModel: Model?,
	OutpostWorkbenchId: string?,
	ExtractionStashContainerId: string?,
	ExtractionStashModel: Model?,
	StashExtractPrompt: ProximityPrompt?,
	SupplyCrateContainerId: string?,
	SupplyCrateModel: Model?,
	ExtractionTerminalModel: Model?,
	ExtractionTerminalPrompt: ProximityPrompt?,
	ExtractionTerminalIndicator: BasePart?,
	ArenaGroundPart: BasePart?,
	RespawnPosition: Vector3,
	DroppedContainerIds: { string },
	ActiveExplosives: { ActiveExplosiveRecord },
	TcPieceUid: string?,
	TcCaptured: boolean,
	TcHackActive: boolean,
	TcHackStartTime: number,
	TcHackPrompt: ProximityPrompt?,
	LivesLeft: number,
	MaxLives: number,
	LivesSpent: number,
	RaiderSpentScrapValue: number,
	DeathPoints: { DeathGhostPoint },
	LastDamagedAt: number,
	Extracting: boolean,
	ExtractionCountdownActive: boolean,
	ExtractionCountdownStart: number,
	ExtractionTotalDuration: number,
	ExtractionSirenSound: Sound?,
	ExtractionBeaconPart: BasePart?,
	StashExtracted: boolean,
	PendingReturnOnRespawn: boolean,
	ReturnPosition: Vector3?,
	RaidId: string,
	ReservedAccessCode: string?,
	AlarmTriggered: boolean,
	Defender: Player?,
	DefenderReturnPos: Vector3?,
	DefenderJanitor: Janitor.Janitor?,
	Janitor: Janitor.Janitor,
}

export type PendingTeleport = {
	TargetPlaceId: number,
	Options: TeleportOptions,
	IsReturningToMap: boolean,
	IsDefenderTeleport: boolean?,
	TargetName: string,
	LaunchCostBatch: { ItemBatchEntry }?,
}

export type PendingDefenseAlarm = {
	RaidId: string,
	TargetUserId: number,
	TargetName: string,
	RaiderName: string,
	TargetBaseTier: number,
	ReservedAccessCode: string,
	IsStudioMock: boolean,
	PromptExpiresAt: number,
	Accepted: boolean,
	PrepEndsAt: number,
}

local RAID_STRUCTURES_FOLDER_NAME = "RaidTargetStructures"
local RAID_OUTPOST_STRUCTURES_FOLDER_NAME = "RaidOutpostStructures"
local LOOT_CONTAINERS_FOLDER_NAME = "LootContainers"
local STUDIO_MOCK_RAID_ORIGIN = Vector3.new(300, 0, 300)
local RAID_ALARM_TOPIC = "MyRobloxGame_RaidAlarm"
local EXTRACTION_SIREN_SOUND_ID = "rbxasset://sounds/action_falling.ogg"
local RAID_DURATION = Types.RAID_DURATION
local LIST_COOLDOWN = 1.0
local EXPLOSIVE_PLACE_COOLDOWN = 0.5
local MAX_HIT_SURFACE_OFFSET = 4.0

local activeSessions: { [Player]: RaidSession } = {}
local activeSessionByRaidId: { [string]: RaidSession } = {}
local activeSessionByTargetUserId: { [number]: RaidSession } = {}
local pendingDefenseAlarms: { [Player]: PendingDefenseAlarm } = {}
local lastListRequest: { [Player]: number } = {}
local lastExplosivePlaceTime: { [Player]: number } = {}
local teleportInProgress: { [Player]: boolean } = {}
local pendingTeleports: { [Player]: PendingTeleport } = {}

local function hasAnySlots(inv: Inventory, maxSlots: number): boolean
	for i = 1, maxSlots do
		local slot = inv[i]
		if slot ~= nil and slot.Count > 0 then
			return true
		end
	end
	return false
end

local function getOrCreateFolder(name: string): Folder
	local existing = Workspace:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = Workspace
	return folder
end

local function getAliveCharacterParts(player: Player): (Model?, BasePart?, Humanoid?)
	return SecurityService.GetAliveCharacterRoot(player)
end

local function sendRaidHud(player: Player, state: RaidHudState)
	if player.Parent ~= Players then
		return
	end
	Net.GetEvent(Net.Events.RaidHudSync):FireClient(player, state)
end

local function storageMapToInventory(storage: { [string]: Slot }?, maxSlots: number): Inventory
	local inv: Inventory = {}
	if type(storage) ~= "table" then
		return inv
	end

	for k, v in storage do
		local slotIndex = tonumber(k)
		if
			slotIndex ~= nil
			and slotIndex >= 1
			and slotIndex <= maxSlots
			and slotIndex % 1 == 0
			and type(v) == "table"
			and type(v.Id) == "string"
			and type(v.Count) == "number"
			and v.Count > 0
		then
			inv[slotIndex] = {
				Id = v.Id,
				Count = math.floor(v.Count),
			}
		end
	end

	return inv
end

local function closestPointOnModel(model: Model, point: Vector3): Vector3
	local bestPoint: Vector3? = nil
	local bestDistSq = math.huge

	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			local localPos = desc.CFrame:PointToObjectSpace(point)
			local half = desc.Size * 0.5
			local clamped = Vector3.new(
				math.clamp(localPos.X, -half.X, half.X),
				math.clamp(localPos.Y, -half.Y, half.Y),
				math.clamp(localPos.Z, -half.Z, half.Z)
			)
			local worldClosest = desc.CFrame:PointToWorldSpace(clamped)
			local delta = worldClosest - point
			local distSq = delta.X * delta.X + delta.Y * delta.Y + delta.Z * delta.Z
			if distSq < bestDistSq then
				bestDistSq = distSq
				bestPoint = worldClosest
			end
		end
	end

	if bestPoint ~= nil then
		return bestPoint
	end

	local cf, size = model:GetBoundingBox()
	local localPos = cf:PointToObjectSpace(point)
	local half = size * 0.5
	return cf:PointToWorldSpace(
		Vector3.new(
			math.clamp(localPos.X, -half.X, half.X),
			math.clamp(localPos.Y, -half.Y, half.Y),
			math.clamp(localPos.Z, -half.Z, half.Z)
		)
	)
end

local function costMapToBatch(costMap: { [string]: number }): { ItemBatchEntry }
	local batch: { ItemBatchEntry } = {}
	for itemId, count in costMap do
		if count > 0 then
			table.insert(batch, { Id = itemId, Count = count })
		end
	end
	return batch
end

local function buildRaidHudState(session: RaidSession, statusText: string?): RaidHudState
	local elapsed = os.clock() - session.StartTime
	local timeLeft = math.max(0, math.ceil(session.Duration - elapsed))
	local hackProgress = 0
	if session.TcCaptured then
		hackProgress = 1
	elseif session.TcHackActive then
		hackProgress = math.clamp((os.clock() - session.TcHackStartTime) / Config.Raid.TcHackDuration, 0, 1)
	end
	local extActive = session.ExtractionCountdownActive == true
	local extTotal = if session.ExtractionTotalDuration > 0
		then session.ExtractionTotalDuration
		else Config.Raid.StashExtractionDuration
	local extLeft = 0
	if extActive then
		extLeft = math.max(0, math.ceil(extTotal - (os.clock() - session.ExtractionCountdownStart)))
	end
	local finalStatus = statusText
	if finalStatus == nil and extActive then
		finalStatus = string.format("STASH EXTRACTION: %ds (SIREEN ACTIVE)", extLeft)
	end
	return {
		Active = true,
		TargetName = session.TargetName,
		TargetBaseTier = session.TargetBaseTier,
		TimeLeft = timeLeft,
		StatusText = finalStatus,
		TcCaptured = session.TcCaptured,
		TcHackProgress = hackProgress,
		TcHackActive = session.TcHackActive,
		LivesLeft = session.LivesLeft,
		MaxLives = session.MaxLives,
		StashItemCount = RaidOutpost.CountStashItems(session),
		CanExtract = session.TcCaptured and not extActive,
		ExtractionActive = extActive,
		ExtractionTimeLeft = extLeft,
		ExtractionTotalTime = extTotal,
	}
end

local function syncSessionHud(session: RaidSession, statusText: string?)
	sendRaidHud(session.Raider, buildRaidHudState(session, statusText))
end

local function sendBuildFeedback(player: Player, success: boolean, message: string)
	if player.Parent ~= Players then
		return
	end
	Net.GetEvent(Net.Events.BuildFeedback):FireClient(player, {
		Success = success,
		Message = message,
	})
end

local function teleportCharacterToPosition(player: Player, targetPos: Vector3)
	local character = player.Character
	if not character then
		return
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(targetPos)
	else
		character:PivotTo(CFrame.new(targetPos))
	end
end

local function isCharacterInvulnerable(charModel: Model): boolean
	return charModel:GetAttribute("RaidInvulnerable") == true or charModel:FindFirstChildOfClass("ForceField") ~= nil
end

local function applySpawnProtection(character: Model)
	local existingField = character:FindFirstChild("RaidSpawnProtection")
	if existingField then
		existingField:Destroy()
	end
	local ff = Instance.new("ForceField")
	ff.Name = "RaidSpawnProtection"
	ff.Visible = true
	ff.Parent = character
	character:SetAttribute("RaidInvulnerable", true)

	task.delay(Config.Raid.SpawnInvulnerabilityDuration, function()
		if ff.Parent ~= nil then
			ff:Destroy()
		end
		if character.Parent ~= nil then
			character:SetAttribute("RaidInvulnerable", false)
		end
	end)
end

local function getDefaultSpawnPosition(): Vector3
	local spawnLoc = Workspace:FindFirstChildOfClass("SpawnLocation")
	if spawnLoc then
		return spawnLoc.Position + Vector3.new(0, 4, 0)
	end
	return Vector3.new(0, 6, 0)
end

RaidState.HasAnySlots = hasAnySlots
RaidState.GetOrCreateFolder = getOrCreateFolder
RaidState.GetAliveCharacterParts = getAliveCharacterParts
RaidState.SendRaidHud = sendRaidHud
RaidState.StorageMapToInventory = storageMapToInventory
RaidState.ClosestPointOnModel = closestPointOnModel
RaidState.CostMapToBatch = costMapToBatch
RaidState.BuildRaidHudState = buildRaidHudState
RaidState.SyncSessionHud = syncSessionHud
RaidState.SendBuildFeedback = sendBuildFeedback
RaidState.TeleportCharacterToPosition = teleportCharacterToPosition
RaidState.IsCharacterInvulnerable = isCharacterInvulnerable
RaidState.ApplySpawnProtection = applySpawnProtection
RaidState.GetDefaultSpawnPosition = getDefaultSpawnPosition
RaidState.RAID_STRUCTURES_FOLDER_NAME = RAID_STRUCTURES_FOLDER_NAME
RaidState.RAID_OUTPOST_STRUCTURES_FOLDER_NAME = RAID_OUTPOST_STRUCTURES_FOLDER_NAME
RaidState.LOOT_CONTAINERS_FOLDER_NAME = LOOT_CONTAINERS_FOLDER_NAME
RaidState.STUDIO_MOCK_RAID_ORIGIN = STUDIO_MOCK_RAID_ORIGIN
RaidState.RAID_ALARM_TOPIC = RAID_ALARM_TOPIC
RaidState.EXTRACTION_SIREN_SOUND_ID = EXTRACTION_SIREN_SOUND_ID
RaidState.RAID_DURATION = RAID_DURATION
RaidState.LIST_COOLDOWN = LIST_COOLDOWN
RaidState.EXPLOSIVE_PLACE_COOLDOWN = EXPLOSIVE_PLACE_COOLDOWN
RaidState.MAX_HIT_SURFACE_OFFSET = MAX_HIT_SURFACE_OFFSET
RaidState.ActiveSessions = activeSessions
RaidState.ActiveSessionByRaidId = activeSessionByRaidId
RaidState.ActiveSessionByTargetUserId = activeSessionByTargetUserId
RaidState.PendingDefenseAlarms = pendingDefenseAlarms
RaidState.LastListRequest = lastListRequest
RaidState.LastExplosivePlaceTime = lastExplosivePlaceTime
RaidState.TeleportInProgress = teleportInProgress
RaidState.PendingTeleports = pendingTeleports

return RaidState
