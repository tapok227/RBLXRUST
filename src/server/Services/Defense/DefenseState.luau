--!strict
-- Общие типы, константы и изменяемые таблицы обороны; боезапас хранилища и UI владельца.
-- Таблицы (DefensesByUid, OpenDefenseByPlayer, SlowStates, RaidHooks) используются по ссылке — только мутировать.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local Defenses = require(ReplicatedStorage.Shared.configs.Defenses)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local DataService = require(ServerScriptService.Server.Services.DataService)

type Slot = Types.Slot
type Inventory = Types.Inventory
type BuildPieceType = Types.BuildPieceType
type SavedBuildPiece = Types.SavedBuildPiece
type DefenseConfig = Types.DefenseConfig
type DefenseUiState = Types.DefenseUiState
type ExplosionParams = Types.ExplosionParams
type ExplosionResult = Types.ExplosionResult

export type RegisterDefenseOptions = {
	Uid: string,
	PieceType: BuildPieceType,
	Model: Model,
	BaseWorldCF: CFrame?,
	OwnerUserId: number,
	OwnerPlayer: Player?,
	IsRaidInstance: boolean?,
	IsQaTest: boolean?,
	InfiniteAmmo: boolean?,
	AllowOwnerTarget: boolean?,
	PieceRef: SavedBuildPiece?,
	Hp: number?,
	MaxHp: number?,
	OnSelfDamage: ((uid: string, damage: number) -> ())?,
	OnSelfDestroy: ((uid: string) -> ())?,
	OnStorageChanged: ((uid: string) -> ())?,
}

export type RaidHookBindings = {
	TriggerExplosion: (params: ExplosionParams) -> ExplosionResult,
	NotifyRaiderDamaged: (player: Player) -> (),
}

export type ActiveDefenseRecord = {
	Uid: string,
	PieceType: BuildPieceType,
	Config: DefenseConfig,
	Model: Model,
	BaseWorldCF: CFrame,
	OwnerUserId: number,
	OwnerPlayer: Player?,
	IsRaidInstance: boolean,
	IsQaTest: boolean,
	InfiniteAmmo: boolean,
	AllowOwnerTarget: boolean,
	PieceRef: SavedBuildPiece?,
	Storage: { [string]: Slot },
	Hp: number,
	MaxHp: number,
	LastFireTime: number,
	DisabledUntil: number,
	OpenUntil: number,
	IsDoorOpen: boolean,
	Triggered: boolean,
	LockTarget: Model?,
	LockStartTime: number,
	LastLockEffectTime: number,
	BurstRemaining: number,
	NextBurstShotTime: number,
	Prompt: ProximityPrompt?,
	PromptConn: RBXScriptConnection?,
	OnSelfDamage: ((uid: string, damage: number) -> ())?,
	OnSelfDestroy: ((uid: string) -> ())?,
	OnStorageChanged: ((uid: string) -> ())?,
}

export type SlowState = {
	BaseSpeed: number,
	Token: number,
}

local SCAN_INTERVAL = 0.15
local EFFECT_BROADCAST_RADIUS = 160
local TURRET_PIVOT_HEIGHT = 2.55
local MAX_AMMO_STACK = 64
local MAX_LOS_PASSES = 6

local TURRET_LOCAL_HEAD = CFrame.new(0, 0, 0)
local TURRET_LOCAL_DRUM = CFrame.new(0.9, -0.1, 0.2)
local TURRET_LOCAL_BARREL = CFrame.new(0, 0, -1.65)
local TURRET_LOCAL_MUZZLE = CFrame.new(0, 0, -2.55)
local TURRET_LOCAL_SENSOR = CFrame.new(0, 0.5, -0.65)

local defensesByUid: { [string]: ActiveDefenseRecord } = {}
local openDefenseByPlayer: { [Player]: string } = {}
local slowStates: { [Humanoid]: SlowState } = {}
local raidHooks: RaidHookBindings = {
	TriggerExplosion = function(_params: ExplosionParams): ExplosionResult
		return {
			DamagedStructures = 0,
			DestroyedStructures = 0,
			DamagedHumanoids = 0,
			OccludedStructures = 0,
			OccludedHumanoids = 0,
		}
	end,
	NotifyRaiderDamaged = function(_player: Player) end,
}

local function getDefenseOriginPosition(record: ActiveDefenseRecord): Vector3
	if record.Model.PrimaryPart ~= nil then
		return record.Model.PrimaryPart.Position
	end
	return record.BaseWorldCF.Position
end

local function countStorageAmmo(record: ActiveDefenseRecord): number
	local ammoId = record.Config.AmmoId
	if ammoId == nil then
		return 0
	end
	local total = 0
	local maxSlots = record.Config.AmmoSlots or 0
	for i = 1, maxSlots do
		local slot = record.Storage[tostring(i)]
		if slot ~= nil and slot.Id == ammoId and slot.Count > 0 then
			total += math.floor(slot.Count)
		end
	end
	if record.InfiniteAmmo then
		return math.max(MAX_AMMO_STACK, total)
	end
	return total
end

local function consumeStorageAmmo(record: ActiveDefenseRecord, amount: number): boolean
	local ammoId = record.Config.AmmoId
	if ammoId == nil or amount <= 0 then
		return false
	end
	if record.InfiniteAmmo then
		return true
	end
	if countStorageAmmo(record) < amount then
		return false
	end

	local remaining = amount
	local maxSlots = record.Config.AmmoSlots or 0
	for i = maxSlots, 1, -1 do
		if remaining <= 0 then
			break
		end
		local key = tostring(i)
		local slot = record.Storage[key]
		if slot ~= nil and slot.Id == ammoId and slot.Count > 0 then
			local take = math.min(remaining, slot.Count)
			slot.Count -= take
			remaining -= take
			if slot.Count <= 0 then
				record.Storage[key] = nil
			end
		end
	end

	if record.PieceRef ~= nil then
		record.PieceRef.Storage = record.Storage
	end
	if record.OnStorageChanged ~= nil then
		record.OnStorageChanged(record.Uid)
	end
	return true
end

local function depositStorageAmmo(record: ActiveDefenseRecord, amount: number): number
	local ammoId = record.Config.AmmoId
	local maxSlots = record.Config.AmmoSlots or 0
	if ammoId == nil or maxSlots <= 0 or amount <= 0 then
		return 0
	end

	local remaining = amount
	for i = 1, maxSlots do
		if remaining <= 0 then
			break
		end
		local key = tostring(i)
		local slot = record.Storage[key]
		if slot ~= nil and slot.Id == ammoId and slot.Count < MAX_AMMO_STACK then
			local add = math.min(remaining, MAX_AMMO_STACK - slot.Count)
			slot.Count += add
			remaining -= add
		end
	end
	for i = 1, maxSlots do
		if remaining <= 0 then
			break
		end
		local key = tostring(i)
		if record.Storage[key] == nil then
			local add = math.min(remaining, MAX_AMMO_STACK)
			record.Storage[key] = { Id = ammoId, Count = add }
			remaining -= add
		end
	end

	local added = amount - remaining
	if added > 0 then
		if record.PieceRef ~= nil then
			record.PieceRef.Storage = record.Storage
		end
		if record.OnStorageChanged ~= nil then
			record.OnStorageChanged(record.Uid)
		end
	end
	return added
end

local function storageToInventory(storage: { [string]: Slot }, maxSlots: number): Inventory
	local inv: Inventory = {}
	for i = 1, maxSlots do
		local slot = storage[tostring(i)]
		if slot ~= nil and slot.Count > 0 then
			inv[i] = { Id = slot.Id, Count = math.floor(slot.Count) }
		end
	end
	return inv
end

local function computeOwnerCapacity(owner: Player): (number, number)
	local data = DataService.GetData(owner)
	if data == nil then
		return 0, Defenses.GetCapacityLimit(0)
	end
	local used = 0
	for _, piece in data.Base.Pieces do
		local canonical = BuildingGeometry.CanonicalPieceType(piece.PieceType)
		local defCfg = Defenses.Get(canonical)
		if defCfg ~= nil then
			used += defCfg.CapacityCost
		end
	end
	return used, Defenses.GetCapacityLimit(data.Base.BaseTier)
end

local function buildUiStateForRecord(record: ActiveDefenseRecord, owner: Player): DefenseUiState?
	local ammoId = record.Config.AmmoId
	local ammoSlots = record.Config.AmmoSlots or 0
	if ammoId == nil or ammoSlots <= 0 then
		return nil
	end
	local used, maxCap = computeOwnerCapacity(owner)
	return {
		Uid = record.Uid,
		PieceType = record.PieceType,
		Name = record.Config.Name,
		Hp = math.max(0, math.floor(record.Hp + 0.5)),
		MaxHp = math.max(1, math.floor(record.MaxHp + 0.5)),
		AmmoId = ammoId,
		AmmoCount = countStorageAmmo(record),
		AmmoSlots = ammoSlots,
		Slots = storageToInventory(record.Storage, ammoSlots),
		DefenseUsed = used,
		DefenseMax = maxCap,
	}
end

local function syncDefenseUiForOwner(record: ActiveDefenseRecord)
	local owner = record.OwnerPlayer
	if owner == nil or owner.Parent ~= Players then
		return
	end
	if openDefenseByPlayer[owner] ~= record.Uid then
		return
	end
	local state = buildUiStateForRecord(record, owner)
	if state == nil then
		openDefenseByPlayer[owner] = nil
	end
	Net.GetEvent(Net.Events.DefenseSync):FireClient(owner, state)
end

local function closeDefenseUiForPlayer(player: Player)
	if openDefenseByPlayer[player] ~= nil then
		openDefenseByPlayer[player] = nil
		if player.Parent == Players then
			Net.GetEvent(Net.Events.DefenseSync):FireClient(player, nil)
		end
	end
end

local DefenseState = {}

DefenseState.SCAN_INTERVAL = SCAN_INTERVAL
DefenseState.EFFECT_BROADCAST_RADIUS = EFFECT_BROADCAST_RADIUS
DefenseState.TURRET_PIVOT_HEIGHT = TURRET_PIVOT_HEIGHT
DefenseState.MAX_AMMO_STACK = MAX_AMMO_STACK
DefenseState.MAX_LOS_PASSES = MAX_LOS_PASSES
DefenseState.TURRET_LOCAL_HEAD = TURRET_LOCAL_HEAD
DefenseState.TURRET_LOCAL_DRUM = TURRET_LOCAL_DRUM
DefenseState.TURRET_LOCAL_BARREL = TURRET_LOCAL_BARREL
DefenseState.TURRET_LOCAL_MUZZLE = TURRET_LOCAL_MUZZLE
DefenseState.TURRET_LOCAL_SENSOR = TURRET_LOCAL_SENSOR

DefenseState.DefensesByUid = defensesByUid
DefenseState.OpenDefenseByPlayer = openDefenseByPlayer
DefenseState.SlowStates = slowStates
DefenseState.RaidHooks = raidHooks

DefenseState.GetDefenseOriginPosition = getDefenseOriginPosition
DefenseState.CountStorageAmmo = countStorageAmmo
DefenseState.ConsumeStorageAmmo = consumeStorageAmmo
DefenseState.DepositStorageAmmo = depositStorageAmmo
DefenseState.SyncDefenseUiForOwner = syncDefenseUiForOwner
DefenseState.CloseDefenseUiForPlayer = closeDefenseUiForPlayer

return DefenseState
