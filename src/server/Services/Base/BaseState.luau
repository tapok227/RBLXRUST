--!strict
-- Типы, константы и общие таблицы базы (используются по ссылке — только мутировать) + простые хелперы.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Recipes = require(ReplicatedStorage.Shared.configs.Recipes)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local Net = require(ReplicatedStorage.Shared.Net)
local DataService = require(ServerScriptService.Server.Services.DataService)

type Slot = Types.Slot
type Inventory = Types.Inventory
type ItemBatchEntry = Types.ItemBatchEntry
type BuildPieceType = Types.BuildPieceType
type BuildTier = Types.BuildTier
type SavedBuildPiece = Types.SavedBuildPiece

export type LivePieceRecord = {
	Owner: Player,
	Piece: SavedBuildPiece,
	Model: Model,
	CFrame: CFrame,
	ContainerId: string?,
	LastDamagedAt: number,
}

export type DamageKind = "Explosion" | "Tool" | "Bullet"

export type RaidHooks = {
	StartSelfRaid: ((player: Player) -> boolean)?,
}

local STRUCTURES_FOLDER_NAME = "PlayerBaseStructures"
local BUILD_ACTION_COOLDOWN = 0.15
local REPAIR_HAMMER_COOLDOWN = 0.45

local UPKEEP_ALLOWED_SET: { [string]: boolean } = {}
for _, resId in Config.Upkeep.AllowedResourceIds do
	UPKEEP_ALLOWED_SET[resId] = true
end

local spawnedByPlayer: { [Player]: { [string]: LivePieceRecord } } = {}
local recordsByUid: { [string]: LivePieceRecord } = {}
local occupiedSockets: { [string]: { [string]: string } } = {}
local occupiedWorldKeys: { [string]: string } = {}
local lastBuildActionTime: { [Player]: number } = {}
local teleportInProgress: { [Player]: boolean } = {}
local openTcByPlayer: { [Player]: string } = {}
local raidHooks: RaidHooks = {}

local REQUIRED_WB_BY_PIECE: { [string]: number } = {}
for _, recipe in Recipes do
	if recipe.ResultCount == 1 and recipe.RequiredWorkbench > 0 then
		REQUIRED_WB_BY_PIECE[recipe.ResultId] = recipe.RequiredWorkbench
	end
end

local function getOrCreateStructuresFolder(): Folder
	local existing = Workspace:FindFirstChild(STRUCTURES_FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = STRUCTURES_FOLDER_NAME
	folder.Parent = Workspace
	return folder
end

local function storageMapToInventory(storage: { [string]: Slot }?, maxSlots: number): Inventory
	local inv: Inventory = {}
	if type(storage) ~= "table" then
		return inv
	end
	for k, v in storage do
		local idx = tonumber(k)
		if
			idx
			and idx >= 1
			and idx <= maxSlots
			and idx % 1 == 0
			and type(v) == "table"
			and type(v.Id) == "string"
			and type(v.Count) == "number"
			and v.Count > 0
		then
			inv[idx] = { Id = v.Id, Count = math.floor(v.Count) }
		end
	end
	return inv
end

local function inventoryToStorageMap(slots: Inventory, maxSlots: number): { [string]: Slot }
	local map: { [string]: Slot } = {}
	for i = 1, maxSlots do
		local slot = slots[i]
		if slot ~= nil and slot.Count > 0 then
			map[tostring(i)] = { Id = slot.Id, Count = slot.Count }
		end
	end
	return map
end

local function sendBuildFeedback(player: Player, success: boolean, message: string, baseTier: number?)
	if player.Parent ~= Players then
		return
	end
	Net.GetEvent(Net.Events.BuildFeedback):FireClient(player, {
		Success = success,
		Message = message,
		BaseTier = baseTier,
	})
end

local function isWorkbenchType(canonicalType: BuildPieceType): boolean
	return canonicalType == "workbench_1" or canonicalType == "workbench_2" or canonicalType == "workbench_3"
end

local function createPieceModel(owner: Player, piece: SavedBuildPiece): (Model, CFrame)
	local canonicalType = BuildingGeometry.CanonicalPieceType(piece.PieceType)
	piece.PieceType = canonicalType
	local worldCF = BuildingGeometry.GetPieceWorldCFrame(piece)
	local modelName = string.format("%s_%s", canonicalType, string.sub(piece.Uid, 1, 8))
	local model = BuildingGeometry.CreateModel(canonicalType, worldCF, false, modelName, piece.MountSurface)
	BuildingGeometry.ApplyTierVisuals(model, canonicalType, piece.Tier)

	local maxHp = BuildingGeometry.ComputeMaxHp(canonicalType, piece.Tier)
	BuildingGeometry.ApplyWearVisuals(model, canonicalType, piece.Tier, piece.Hp, maxHp)
	model:SetAttribute("BuildUid", piece.Uid)
	model:SetAttribute("PieceType", canonicalType)
	model:SetAttribute("Tier", piece.Tier)
	if piece.MountSurface ~= nil then
		model:SetAttribute("MountSurface", piece.MountSurface)
	end
	model:SetAttribute("OwnerUserId", owner.UserId)
	model:SetAttribute("PosX", piece.PosX)
	model:SetAttribute("PosY", piece.PosY)
	model:SetAttribute("PosZ", piece.PosZ)
	model:SetAttribute("RotY", piece.RotY)
	model:SetAttribute("Health", piece.Hp)
	model:SetAttribute("Hp", piece.Hp)
	model:SetAttribute("MaxHealth", maxHp)
	model:SetAttribute("MaxHp", maxHp)
	model:SetAttribute("LastDamagedAt", piece.LastDamagedAt or 0)
	model:SetAttribute("LastDamagedServerTime", 0)
	if piece.HasCodeLock == true then
		model:SetAttribute("HasCodeLock", true)
	end
	if piece.LinkedHbhfSensor == true then
		model:SetAttribute("LinkedHbhfSensor", true)
	end
	if canonicalType == "doorway" and piece.HasDoor == true then
		BuildingGeometry.AttachDoorPanel(model, worldCF, piece.Tier, piece.IsDoorOpen == true)
	elseif canonicalType == "smart_door" and piece.IsDoorOpen == true then
		BuildingGeometry.SetDoorOpen(model, true)
	end
	return model, worldCF
end

local function syncBaseState(player: Player)
	if player.Parent ~= Players then
		return
	end
	local data = DataService.GetData(player)
	if data ~= nil then
		Net.GetEvent(Net.Events.BaseStateSync):FireClient(player, data.Base.Pieces)
	end
end

local function collectCharacterExcludes(): { Instance }
	local excludes: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character ~= nil then
			table.insert(excludes, p.Character)
		end
	end
	return excludes
end

local function costMapToBatch(costMap: { [string]: number }): { ItemBatchEntry }
	local entries: { ItemBatchEntry } = {}
	for itemId, count in costMap do
		if count > 0 then
			table.insert(entries, { Id = itemId, Count = count })
		end
	end
	return entries
end

export type BaseServiceApi = {
	ComputeBaseTier: (pieces: { SavedBuildPiece }, hasActiveTc: boolean) -> number,
	GetPlayerBaseTier: (player: Player) -> number,
	BuildToolCupboardState: (player: Player) -> Types.ToolCupboardState?,
	ClearSessionGhosts: (player: Player) -> (),
	CanBuild: (player: Player) -> boolean,
	DamagePiece: (uid: string, rawDamage: number, damageKind: DamageKind, attacker: Player?) -> (boolean, boolean),
}

local BaseState = {}

BaseState.BUILD_ACTION_COOLDOWN = BUILD_ACTION_COOLDOWN
BaseState.REPAIR_HAMMER_COOLDOWN = REPAIR_HAMMER_COOLDOWN
BaseState.UPKEEP_ALLOWED_SET = UPKEEP_ALLOWED_SET
BaseState.REQUIRED_WB_BY_PIECE = REQUIRED_WB_BY_PIECE
BaseState.SpawnedByPlayer = spawnedByPlayer
BaseState.RecordsByUid = recordsByUid
BaseState.OccupiedSockets = occupiedSockets
BaseState.OccupiedWorldKeys = occupiedWorldKeys
BaseState.LastBuildActionTime = lastBuildActionTime
BaseState.TeleportInProgress = teleportInProgress
BaseState.OpenTcByPlayer = openTcByPlayer
BaseState.RaidHooks = raidHooks
BaseState.GetOrCreateStructuresFolder = getOrCreateStructuresFolder
BaseState.StorageMapToInventory = storageMapToInventory
BaseState.InventoryToStorageMap = inventoryToStorageMap
BaseState.SendBuildFeedback = sendBuildFeedback
BaseState.IsWorkbenchType = isWorkbenchType
BaseState.CreatePieceModel = createPieceModel
BaseState.SyncBaseState = syncBaseState
BaseState.CollectCharacterExcludes = collectCharacterExcludes
BaseState.CostMapToBatch = costMapToBatch

return BaseState
