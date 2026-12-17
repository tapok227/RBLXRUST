--!strict
-- Общие типы, константы и утилиты NPC (мир, LOS, поиск игроков).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Janitor = require(ReplicatedStorage.Shared.Janitor)

type NPCConfig = Types.NPCConfig
type NPCState = Types.NPCState
type Inventory = Types.Inventory

export type SpawnMarkerRecord = {
	Part: BasePart,
	NPCType: string,
	Config: NPCConfig,
	RespawnTime: number,
	PatrolRadius: number,
	SpawnPosition: Vector3,
	ActiveNpc: ActiveNpcRecord?,
	RespawnThread: thread?,
	Destroyed: boolean,
}

export type ActiveNpcRecord = {
	Id: string,
	Marker: SpawnMarkerRecord,
	Config: NPCConfig,
	Model: Model,
	Humanoid: Humanoid,
	RootPart: BasePart,
	Head: BasePart,
	Muzzle: BasePart?,
	Janitor: Janitor.Janitor,
	State: NPCState,
	TargetPlayer: Player?,
	ThreatPosition: Vector3?,
	LastSeenTime: number,
	AlertUntil: number,
	StateUntil: number,
	NextMoveTime: number,
	NextAttackTime: number,
	ReturnStartedAt: number,
	StrafeSign: number,
	BurstActive: boolean,
	ActiveBurstThread: thread?,
	AmmoInMag: number,
	ReloadingUntil: number,
	LastStuckCheckTime: number,
	LastStuckPos: Vector3,
	AvoidanceUntil: number,
	AvoidanceGoal: Vector3?,
	Alive: boolean,
	PrevHealth: number,
	HpFill: Frame?,
	HpLabel: TextLabel?,
	HpBillboard: BillboardGui?,
}

local AI_TICK_INTERVAL = 0.25
local TRACER_BROADCAST_RADIUS = 250
local LOOT_LOST_LOS_TIMEOUT = 5.0
local GUARD_ALERT_DELAY = 0.45
local FLEE_DURATION = 6.0
local OUT_OF_COMBAT_REGEN_PER_TICK = 2.0
local MAX_LOS_FILTER_PASSES = 6
local STUCK_CHECK_INTERVAL = 0.75
local STUCK_MIN_MOVE_DIST = 1.1
local AVOIDANCE_DURATION = 1.35

local rng = Random.new()

local function isMainMapPlace(): boolean
	return game.PlaceId ~= Config.Places.PlayerBase and Workspace:GetAttribute("RaidServerMode") ~= true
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

local function hasAnyLootSlots(slots: Inventory): boolean
	for i = 1, Types.INVENTORY_SIZE do
		local slot = slots[i]
		if slot ~= nil and slot.Count > 0 then
			return true
		end
	end
	return false
end

local function getAlivePlayerParts(player: Player): (Model?, BasePart?, Humanoid?)
	if player.Parent ~= Players then
		return nil, nil, nil
	end
	if player:GetAttribute("InRaid") == true then
		return nil, nil, nil
	end
	local character = player.Character
	if not character then
		return nil, nil, nil
	end
	if character:GetAttribute("RaidInvulnerable") == true or character:FindFirstChildOfClass("ForceField") ~= nil then
		return nil, nil, nil
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if hrp and hrp:IsA("BasePart") and humanoid and humanoid.Health > 0 then
		return character, hrp, humanoid
	end
	return nil, nil, nil
end

local function raycastGroundY(x: number, refY: number, z: number, excludeList: { Instance }): number?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeList

	local origin = Vector3.new(x, refY + 12, z)
	local result = Workspace:Raycast(origin, Vector3.new(0, -45, 0), params)
	if result then
		return result.Position.Y
	end
	return nil
end

local function buildEnvironmentExcludeList(): { Instance }
	local exclude: { Instance } = {}
	local activeFolder = Workspace:FindFirstChild("ActiveNPCs")
	if activeFolder then
		table.insert(exclude, activeFolder)
	end
	local spawnsFolder = Workspace:FindFirstChild("NPCSpawns")
	if spawnsFolder then
		table.insert(exclude, spawnsFolder)
	end
	local lootFolder = Workspace:FindFirstChild("LootContainers")
	if lootFolder then
		table.insert(exclude, lootFolder)
	end
	return exclude
end

local function hasLineOfSight(
	origin: Vector3,
	targetPart: BasePart,
	targetChar: Model,
	excludeBase: { Instance }
): boolean
	local delta = targetPart.Position - origin
	if delta.Magnitude <= 0.1 then
		return true
	end

	local excludeCopy = table.clone(excludeBase)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeCopy

	for _ = 1, MAX_LOS_FILTER_PASSES do
		local result = Workspace:Raycast(origin, delta, params)
		if result == nil then
			return true
		end
		if result.Instance:IsDescendantOf(targetChar) then
			return true
		end
		if result.Instance.CanCollide == false and not result.Instance:IsA("Terrain") then
			table.insert(excludeCopy, result.Instance)
			params.FilterDescendantsInstances = excludeCopy
		else
			return false
		end
	end

	return false
end

local function findNearestPlayer(
	origin: Vector3,
	radius: number,
	requireLos: boolean,
	excludeBase: { Instance }
): (Player?, Model?, BasePart?, number)
	local bestPlayer: Player? = nil
	local bestChar: Model? = nil
	local bestHrp: BasePart? = nil
	local bestDist = radius + 0.01

	for _, player in Players:GetPlayers() do
		local char, hrp = getAlivePlayerParts(player)
		if char ~= nil and hrp ~= nil then
			local dist = (hrp.Position - origin).Magnitude
			if dist <= radius and dist < bestDist then
				if not requireLos or hasLineOfSight(origin, hrp, char, excludeBase) then
					bestDist = dist
					bestPlayer = player
					bestChar = char
					bestHrp = hrp
				end
			end
		end
	end

	return bestPlayer, bestChar, bestHrp, bestDist
end

local NpcCommon = {}

NpcCommon.AI_TICK_INTERVAL = AI_TICK_INTERVAL
NpcCommon.TRACER_BROADCAST_RADIUS = TRACER_BROADCAST_RADIUS
NpcCommon.LOOT_LOST_LOS_TIMEOUT = LOOT_LOST_LOS_TIMEOUT
NpcCommon.GUARD_ALERT_DELAY = GUARD_ALERT_DELAY
NpcCommon.FLEE_DURATION = FLEE_DURATION
NpcCommon.OUT_OF_COMBAT_REGEN_PER_TICK = OUT_OF_COMBAT_REGEN_PER_TICK
NpcCommon.STUCK_CHECK_INTERVAL = STUCK_CHECK_INTERVAL
NpcCommon.STUCK_MIN_MOVE_DIST = STUCK_MIN_MOVE_DIST
NpcCommon.AVOIDANCE_DURATION = AVOIDANCE_DURATION
NpcCommon.Rng = rng

NpcCommon.IsMainMapPlace = isMainMapPlace
NpcCommon.GetOrCreateFolder = getOrCreateFolder
NpcCommon.HasAnyLootSlots = hasAnyLootSlots
NpcCommon.GetAlivePlayerParts = getAlivePlayerParts
NpcCommon.RaycastGroundY = raycastGroundY
NpcCommon.BuildEnvironmentExcludeList = buildEnvironmentExcludeList
NpcCommon.HasLineOfSight = hasLineOfSight
NpcCommon.FindNearestPlayer = findNearestPlayer

return NpcCommon
