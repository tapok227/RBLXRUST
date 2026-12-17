--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Signal = require(ReplicatedStorage.Shared.Signal)
local DataState = require(ServerScriptService.Server.Services.Data.DataState)
local DataMigrations = require(ServerScriptService.Server.Services.Data.Migrations)
local RaidRegistry = require(ServerScriptService.Server.Services.Data.RaidRegistry)
local ProfileSession = require(ServerScriptService.Server.Services.Data.ProfileSession)

type PlayerData = Types.PlayerData
type InventorySlot = Types.InventorySlot
type NetResult<T> = Types.NetResult<T>
type DefenseLogEntry = Types.DefenseLogEntry

local CURRENT_SCHEMA_VERSION = DataState.CURRENT_SCHEMA_VERSION
local MAX_SAVED_DEFENSE_REPORTS = DataState.MAX_SAVED_DEFENSE_REPORTS
local MOCK_RAID_TARGET_USER_ID = DataState.MOCK_RAID_TARGET_USER_ID
local Profiles = DataState.Profiles
local RuntimeData = DataState.RuntimeData
local beforeUnloadCallbacks = DataState.beforeUnloadCallbacks
local dataLoadedSignal = DataState.dataLoadedSignal
local deepCloneValue = DataState.deepCloneValue
local inBeforeUnload = DataState.inBeforeUnload
local runBeforeUnload = DataState.runBeforeUnload
local unloadedByPlayer = DataState.unloadedByPlayer
local registerRaidableBaseByUserId = RaidRegistry.registerRaidableBaseByUserId
local onPlayerRemoving = ProfileSession.onPlayerRemoving
local syncRuntimeToProfile = ProfileSession.syncRuntimeToProfile

local arrivalHandler: ((player: Player) -> ())? = nil
local isInitialized = false

local DataService = {
	CURRENT_SCHEMA_VERSION = CURRENT_SCHEMA_VERSION,
	DataLoaded = dataLoadedSignal,
	MOCK_RAID_TARGET_USER_ID = MOCK_RAID_TARGET_USER_ID,
}

DataService.MigrateProfileData = DataMigrations.MigrateProfileData
DataService.Migrations = DataMigrations.Migrations
DataService.ConsumeDefenseReports = RaidRegistry.ConsumeDefenseReports
DataService.GetPresetDisplayName = RaidRegistry.GetPresetDisplayName
DataService.GetPresetTargets = RaidRegistry.GetPresetTargets
DataService.GetPresetTier = RaidRegistry.GetPresetTier
DataService.GetRaidTargets = RaidRegistry.GetRaidTargets
DataService.LoadBaseSnapshot = RaidRegistry.LoadBaseSnapshot
DataService.RecordRaidDefenseReport = RaidRegistry.RecordRaidDefenseReport
DataService.ComputeInventoryHash = ProfileSession.ComputeInventoryHash
DataService.GetData = ProfileSession.GetData
DataService.IsTeleporting = ProfileSession.IsTeleporting
DataService.IsTransferLocked = ProfileSession.IsTransferLocked
DataService.IsTransferring = ProfileSession.IsTransferring
DataService.LoadProfileForPlayer = ProfileSession.LoadProfileForPlayer
DataService.ReleaseForTeleport = ProfileSession.ReleaseForTeleport
DataService.RestoreAfterFailedTeleport = ProfileSession.RestoreAfterFailedTeleport
DataService.SetTransferLock = ProfileSession.SetTransferLock
DataService.SetTransferring = ProfileSession.SetTransferring

export type LoadProfileOptions = ProfileSession.LoadProfileOptions

function DataService.GetPlayerInventoryHash(player: Player): string?
	local profile = Profiles[player]
	if profile == nil or not profile:IsActive() then
		return nil
	end
	local runtime = RuntimeData[player]
	if runtime == nil then
		return nil
	end
	return DataService.ComputeInventoryHash(runtime.Inventory, runtime.Equipment)
end

function DataService.FlushBeforeUnload(player: Player): boolean
	local profile = Profiles[player]
	local runtimePlayerData = RuntimeData[player]
	if profile == nil or not profile:IsActive() or runtimePlayerData == nil then
		return false
	end
	runBeforeUnload(player, runtimePlayerData)
	syncRuntimeToProfile(profile, runtimePlayerData)
	return true
end

function DataService.ResetUnloadFlag(player: Player)
	if Profiles[player] ~= nil then
		unloadedByPlayer[player] = false
	end
end

function DataService.SetArrivalHandler(handler: (player: Player) -> ())
	arrivalHandler = handler
end

function DataService.GetProfileSnapshot(player: Player): PlayerData?
	local profile = Profiles[player]
	if profile ~= nil and profile:IsActive() then
		local runtime = RuntimeData[player]
		if runtime ~= nil then
			return deepCloneValue(runtime) :: PlayerData
		end
	end
	return nil
end

function DataService.GetInventorySlot(player: Player, slotIndex: number): InventorySlot?
	if not Types.IsValidInteger(slotIndex, 1, Types.INVENTORY_SIZE) then
		return nil
	end
	local profile = Profiles[player]
	if profile == nil or not profile:IsActive() then
		return nil
	end
	local runtime = RuntimeData[player]
	if runtime == nil then
		return nil
	end
	local slot = runtime.Inventory[slotIndex]
	if slot == nil then
		return nil
	end
	return {
		Id = slot.Id,
		Count = slot.Count,
	}
end

function DataService.SetInventorySlot(
	player: Player,
	slotIndex: number,
	slot: InventorySlot?
): NetResult<InventorySlot?>
	if DataService.IsTransferring(player) and not inBeforeUnload[player] then
		return {
			Ok = false,
			ErrorCode = "TRANSFER_LOCKED",
			Message = "Cannot modify inventory while player transfer is in progress.",
		}
	end
	local data = DataService.GetData(player)
	if data == nil then
		return {
			Ok = false,
			ErrorCode = "PROFILE_NOT_LOADED",
			Message = "Player profile is not active.",
		}
	end
	if not Types.IsValidInteger(slotIndex, 1, Types.INVENTORY_SIZE) then
		return {
			Ok = false,
			ErrorCode = "INVALID_SLOT_INDEX",
			Message = string.format("Slot index must be between 1 and %d.", Types.INVENTORY_SIZE),
		}
	end
	if slot ~= nil and not Types.IsValidInventorySlot(slot) then
		return {
			Ok = false,
			ErrorCode = "INVALID_SLOT",
			Message = "Invalid inventory slot payload.",
		}
	end

	if slot == nil then
		data.Inventory[slotIndex] = nil
		return {
			Ok = true,
			Data = nil,
		}
	end

	local copy: InventorySlot = {
		Id = slot.Id,
		Count = math.floor(slot.Count),
	}
	data.Inventory[slotIndex] = copy
	return {
		Ok = true,
		Data = {
			Id = copy.Id,
			Count = copy.Count,
		},
	}
end

local READABLE_PROFILE_FIELDS: { [string]: boolean } = table.freeze({
	SchemaVersion = true,
	DataVersion = true,
	Version = true,
	Inventory = true,
	Equipment = true,
	Stats = true,
	Base = true,
	UnlockedBlueprints = true,
	DefenseLogs = true,
	BaseBlueprints = true,
	LastStarterKitAt = true,
})

local READONLY_PROFILE_FIELDS: { [string]: boolean } = table.freeze({
	SchemaVersion = true,
	DataVersion = true,
	Version = true,
})

local WRITABLE_PROFILE_FIELDS: { [string]: boolean } = table.freeze({
	Inventory = true,
	Equipment = true,
	Stats = true,
	Base = true,
	UnlockedBlueprints = true,
	DefenseLogs = true,
	BaseBlueprints = true,
	LastStarterKitAt = true,
})

function DataService.GetField(player: Player, fieldName: string): any
	if not READABLE_PROFILE_FIELDS[fieldName] then
		return nil
	end
	local profile = Profiles[player]
	if profile == nil or not profile:IsActive() then
		return nil
	end
	local runtime = RuntimeData[player]
	if runtime == nil then
		return nil
	end
	return deepCloneValue((runtime :: { [string]: any })[fieldName])
end

function DataService.SetField(player: Player, fieldName: string, value: any): NetResult<boolean>
	if DataService.IsTransferring(player) and not inBeforeUnload[player] then
		return {
			Ok = false,
			ErrorCode = "TRANSFER_LOCKED",
			Message = "Cannot modify profile while player transfer is in progress.",
		}
	end
	if READONLY_PROFILE_FIELDS[fieldName] then
		return {
			Ok = false,
			ErrorCode = "READONLY_FIELD",
			Message = string.format("Field '%s' is read-only.", fieldName),
		}
	end
	if not WRITABLE_PROFILE_FIELDS[fieldName] then
		return {
			Ok = false,
			ErrorCode = "INVALID_FIELD",
			Message = string.format("Unknown profile field '%s'.", tostring(fieldName)),
		}
	end
	local data = DataService.GetData(player)
	if data == nil then
		return {
			Ok = false,
			ErrorCode = "PROFILE_NOT_LOADED",
			Message = "Player profile is not active.",
		}
	end

	if fieldName == "LastStarterKitAt" then
		if value ~= nil and (not Types.IsFiniteNumber(value) or (value :: number) < 0) then
			return {
				Ok = false,
				ErrorCode = "INVALID_VALUE",
				Message = "LastStarterKitAt must be a non-negative finite number.",
			}
		end
		data.LastStarterKitAt = if value ~= nil then math.floor(value :: number) else 0
	else
		if type(value) ~= "table" then
			return {
				Ok = false,
				ErrorCode = "INVALID_VALUE",
				Message = string.format("Field '%s' must be a table.", fieldName),
			}
		end
		(data :: { [string]: any })[fieldName] = deepCloneValue(value)
	end

	return {
		Ok = true,
		Data = true,
	}
end

function DataService.UpdateProfile(player: Player, mutator: (data: PlayerData) -> ()): NetResult<boolean>
	if DataService.IsTransferring(player) and not inBeforeUnload[player] then
		return {
			Ok = false,
			ErrorCode = "TRANSFER_LOCKED",
			Message = "Cannot mutate profile while player transfer is in progress.",
		}
	end
	local data = DataService.GetData(player)
	if data == nil then
		return {
			Ok = false,
			ErrorCode = "PROFILE_NOT_LOADED",
			Message = "Player profile is not active.",
		}
	end
	local ok, err = pcall(mutator, data)
	if not ok then
		return {
			Ok = false,
			ErrorCode = "MUTATOR_ERROR",
			Message = tostring(err),
		}
	end
	return {
		Ok = true,
		Data = true,
	}
end

function DataService.OnDataLoaded(callback: (player: Player, data: PlayerData) -> ()): Signal.Connection
	local conn = dataLoadedSignal:Connect(callback)
	for player, profile in Profiles do
		if profile:IsActive() then
			local data = RuntimeData[player]
			if data ~= nil then
				task.spawn(callback, player, data)
			end
		end
	end
	return conn
end

function DataService.OnBeforeUnload(callback: (player: Player, data: PlayerData) -> ())
	table.insert(beforeUnloadCallbacks, callback)
end

function DataService.RegisterRaidableBase(player: Player)
	local data = DataService.GetData(player)
	if data == nil or #data.Base.Pieces <= 0 then
		return
	end
	registerRaidableBaseByUserId(player.UserId, #data.Base.Pieces)
end

function DataService.AppendDefenseLog(player: Player, entry: DefenseLogEntry)
	local data = DataService.GetData(player)
	if data == nil then
		return
	end
	if type(data.DefenseLogs) ~= "table" then
		data.DefenseLogs = {}
	end
	table.insert(data.DefenseLogs, entry)
	while #data.DefenseLogs > MAX_SAVED_DEFENSE_REPORTS do
		table.remove(data.DefenseLogs, 1)
	end
end

local function handlePlayerAdded(player: Player)
	if arrivalHandler ~= nil then
		arrivalHandler(player)
	else
		DataService.LoadProfileForPlayer(player, nil)
	end
end

function DataService.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	Players.PlayerAdded:Connect(handlePlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	for _, player in Players:GetPlayers() do
		task.spawn(handlePlayerAdded, player)
	end
end

return DataService
