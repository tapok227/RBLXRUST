--!strict
-- Вынесено из DataService.luau (фаза 2 REFACTOR_PLAN). Тела функций перенесены без изменений.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Signal = require(ReplicatedStorage.Shared.Signal)
local ProfileStore = require(ServerScriptService.Server.Vendor.ProfileStore)

type PlayerData = Types.PlayerData

local DataState = {}

local CURRENT_SCHEMA_VERSION: number = Types.CURRENT_SCHEMA_VERSION
local PROFILE_STORE_NAME = "PlayerData_v1"

local MOCK_RAID_TARGET_USER_ID = -1001

local MAX_SAVED_DEFENSE_REPORTS = 5

local DATA_TEMPLATE = {
	SchemaVersion = CURRENT_SCHEMA_VERSION,
	DataVersion = CURRENT_SCHEMA_VERSION,
	Version = CURRENT_SCHEMA_VERSION,
	Inventory = {},
	Equipment = {},
	Stats = {
		Health = Types.MAX_HEALTH,
		Hunger = Types.MAX_HUNGER,
		Thirst = Types.MAX_THIRST,
		WellFedEndTime = 0,
		WellFedStaminaMult = 1.0,
	},
	Base = {
		Pieces = {},
		BaseTier = 0,
		LastUpkeepTimestamp = 0,
		SerializedBlocks = "",
		ContainerSidecar = {},
	},
	UnlockedBlueprints = {},
	DefenseLogs = {},
	BaseBlueprints = {},
	LastStarterKitAt = 0,
}

local PlayerStore = ProfileStore.New(PROFILE_STORE_NAME, DATA_TEMPLATE)

local Profiles: { [Player]: any } = {}
local RuntimeData: { [Player]: PlayerData } = {}
local unloadedByPlayer: { [Player]: boolean } = {}
local transferringPlayers: { [Player]: boolean } = {}
local releasingPlayers: { [Player]: boolean } = {}
local inBeforeUnload: { [Player]: boolean } = {}
local beforeUnloadCallbacks: { (player: Player, data: PlayerData) -> () } = {}

local lastRegisteredPieceCount: { [number]: number } = {}
local registerInFlight: { [number]: boolean } = {}

local dataLoadedSignal: Signal.Signal<Player, PlayerData> = Signal.new()

local function runBeforeUnload(player: Player, data: PlayerData)
	if unloadedByPlayer[player] then
		return
	end
	unloadedByPlayer[player] = true
	inBeforeUnload[player] = true
	for _, callback in beforeUnloadCallbacks do
		local ok, err = pcall(callback, player, data)
		if not ok then
			warn(string.format("[DataService] OnBeforeUnload callback error: %s", tostring(err)))
		end
	end
	inBeforeUnload[player] = nil
end

local function deepCloneValue(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local cloned: { [any]: any } = {}
	for k, v in value do
		cloned[deepCloneValue(k)] = deepCloneValue(v)
	end
	return cloned
end

DataState.CURRENT_SCHEMA_VERSION = CURRENT_SCHEMA_VERSION
DataState.MAX_SAVED_DEFENSE_REPORTS = MAX_SAVED_DEFENSE_REPORTS
DataState.MOCK_RAID_TARGET_USER_ID = MOCK_RAID_TARGET_USER_ID
DataState.PlayerStore = PlayerStore
DataState.Profiles = Profiles
DataState.RuntimeData = RuntimeData
DataState.beforeUnloadCallbacks = beforeUnloadCallbacks
DataState.dataLoadedSignal = dataLoadedSignal
DataState.deepCloneValue = deepCloneValue
DataState.inBeforeUnload = inBeforeUnload
DataState.lastRegisteredPieceCount = lastRegisteredPieceCount
DataState.registerInFlight = registerInFlight
DataState.releasingPlayers = releasingPlayers
DataState.runBeforeUnload = runBeforeUnload
DataState.transferringPlayers = transferringPlayers
DataState.unloadedByPlayer = unloadedByPlayer

return DataState
