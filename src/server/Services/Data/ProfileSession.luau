--!strict
-- Вынесено из DataService.luau (фаза 2 REFACTOR_PLAN). Тела функций перенесены без изменений.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local BaseSerializer = require(ReplicatedStorage.Shared.BaseSerializer)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local DataState = require(ServerScriptService.Server.Services.Data.DataState)
local Serialization = require(ServerScriptService.Server.Services.Data.Serialization)
local BaseSerialization = require(ServerScriptService.Server.Services.Data.BaseSerialization)
local DataMigrations = require(ServerScriptService.Server.Services.Data.Migrations)
local RaidRegistry = require(ServerScriptService.Server.Services.Data.RaidRegistry)

type PlayerData = Types.PlayerData
type EquipmentMap = Types.EquipmentMap

local CURRENT_SCHEMA_VERSION = DataState.CURRENT_SCHEMA_VERSION
local PlayerStore = DataState.PlayerStore
local Profiles = DataState.Profiles
local RuntimeData = DataState.RuntimeData
local dataLoadedSignal = DataState.dataLoadedSignal
local inBeforeUnload = DataState.inBeforeUnload
local lastRegisteredPieceCount = DataState.lastRegisteredPieceCount
local registerInFlight = DataState.registerInFlight
local releasingPlayers = DataState.releasingPlayers
local runBeforeUnload = DataState.runBeforeUnload
local transferringPlayers = DataState.transferringPlayers
local unloadedByPlayer = DataState.unloadedByPlayer
local deserializeBlueprints = Serialization.deserializeBlueprints
local deserializeDefenseLogs = Serialization.deserializeDefenseLogs
local deserializeEquipment = Serialization.deserializeEquipment
local deserializeInventory = Serialization.deserializeInventory
local deserializeStats = Serialization.deserializeStats
local isValidFiniteInteger = Serialization.isValidFiniteInteger
local serializeBlueprints = Serialization.serializeBlueprints
local serializeDefenseLogs = Serialization.serializeDefenseLogs
local serializeEquipment = Serialization.serializeEquipment
local serializeInventory = Serialization.serializeInventory
local serializeStats = Serialization.serializeStats
local deserializeBase = BaseSerialization.deserializeBase
local deserializeBaseBlueprints = BaseSerialization.deserializeBaseBlueprints
local serializeBase = BaseSerialization.serializeBase
local serializeBaseBlueprints = BaseSerialization.serializeBaseBlueprints
local resolveSchemaVersion = DataMigrations.resolveSchemaVersion
local registerRaidableBaseByUserId = RaidRegistry.registerRaidableBaseByUserId

local ProfileSession = {}

local TELEPORT_RELEASE_TIMEOUT = 8

local DEFAULT_SESSION_RETRY_DELAYS: { number } = { 0.5, 1, 2, 4 }

export type LoadProfileOptions = {
	ExpectedInventoryHash: string?,
	WaitForSessionRelease: boolean?,
	RetryDelays: { number }?,
}

local function syncRuntimeToProfile(profile: any, runtimePlayerData: PlayerData)
	profile.Data.SchemaVersion = runtimePlayerData.SchemaVersion
	profile.Data.DataVersion = runtimePlayerData.SchemaVersion
	profile.Data.Version = runtimePlayerData.SchemaVersion
	profile.Data.Inventory = serializeInventory(runtimePlayerData.Inventory)
	profile.Data.Equipment = serializeEquipment(runtimePlayerData.Equipment)
	profile.Data.Stats = serializeStats(runtimePlayerData.Stats)
	profile.Data.Base = serializeBase(runtimePlayerData.Base)
	profile.Data.UnlockedBlueprints = serializeBlueprints(runtimePlayerData.UnlockedBlueprints)
	profile.Data.DefenseLogs = serializeDefenseLogs(runtimePlayerData.DefenseLogs)
	profile.Data.BaseBlueprints = serializeBaseBlueprints(runtimePlayerData.BaseBlueprints)
	profile.Data.LastStarterKitAt = if isValidFiniteInteger(runtimePlayerData.LastStarterKitAt)
			and (runtimePlayerData.LastStarterKitAt :: number) >= 0
		then math.floor(runtimePlayerData.LastStarterKitAt :: number)
		else 0
end

local function computeFnv1a32(str: string): number
	local hash = 0x811c9dc5
	for i = 1, #str do
		hash = bit32.bxor(hash, string.byte(str, i))
		-- FNV-1a 32-bit prime: 16777619 = 0x01000193
		local low = bit32.band(hash, 0xFFFF) * 0x0193
		local high = (bit32.rshift(hash, 16) * 0x0193 + bit32.band(hash, 0xFFFF) * 0x0100) * 65536
		hash = bit32.band(low + high, 0xFFFFFFFF)
	end
	return hash
end

function ProfileSession.ComputeInventoryHash(inventory: Types.Inventory, equipment: EquipmentMap?): string
	local parts: { string } = {}
	for i = 1, Types.INVENTORY_SIZE do
		local slot = inventory[i]
		if slot ~= nil and type(slot.Id) == "string" and type(slot.Count) == "number" and slot.Count > 0 then
			table.insert(parts, string.format("I:%d:%s:%d;", i, slot.Id, math.floor(slot.Count)))
		end
	end

	if type(equipment) == "table" then
		local equipKeys: { string } = {}
		for key, slot in equipment do
			if type(key) == "string" and slot ~= nil and type(slot.Id) == "string" and slot.Count > 0 then
				table.insert(equipKeys, key)
			end
		end
		table.sort(equipKeys)
		for _, key in equipKeys do
			local slot = equipment[key]
			if slot ~= nil then
				table.insert(parts, string.format("E:%s:%s:%d;", key, slot.Id, math.floor(slot.Count)))
			end
		end
	end

	local canonical = table.concat(parts)
	local crc32Val = BaseSerializer.ComputeCRC32(buffer.fromstring(canonical))
	local fnvVal = computeFnv1a32(canonical)
	return string.format("%08x%08x", crc32Val, fnvVal)
end

local function waitForSessionRelease(player: Player, profileKey: string, retryDelays: { number })
	for attempt, delaySec in retryDelays do
		if player.Parent ~= Players then
			return
		end
		local ok, viewProfile = pcall(function()
			return PlayerStore:GetAsync(profileKey)
		end)
		if not ok or viewProfile == nil then
			return
		end
		local session = (viewProfile :: any).Session
		if session == nil or session.JobId == game.JobId then
			return
		end
		warn(
			string.format(
				"[DataService] SessionLock still held for %s (%d) by job %s; retrying in %.1fs (%d/%d)",
				player.Name,
				player.UserId,
				tostring(session.JobId),
				delaySec,
				attempt,
				#retryDelays
			)
		)
		task.wait(delaySec)
	end
end

function ProfileSession.LoadProfileForPlayer(player: Player, options: LoadProfileOptions?): (boolean, PlayerData?)
	if player.Parent ~= Players then
		return false, nil
	end
	local existingProfile = Profiles[player]
	if existingProfile ~= nil and existingProfile:IsActive() then
		local existingData = RuntimeData[player]
		if existingData ~= nil then
			return true, existingData
		end
	end

	local profileKey = string.format("Player_%d", player.UserId)
	local retryDelays = if options ~= nil and options.RetryDelays ~= nil
		then options.RetryDelays
		else DEFAULT_SESSION_RETRY_DELAYS

	if options ~= nil and options.WaitForSessionRelease == true then
		waitForSessionRelease(player, profileKey, retryDelays)
	end

	local profile: any = nil
	local maxAttempts = #retryDelays + 1
	for attempt = 1, maxAttempts do
		if player.Parent ~= Players then
			return false, nil
		end
		profile = PlayerStore:StartSessionAsync(profileKey, {
			Cancel = function()
				return player.Parent ~= Players
			end,
		})
		if profile ~= nil then
			break
		end
		if attempt <= #retryDelays and player.Parent == Players then
			local delaySec = retryDelays[attempt]
			warn(
				string.format(
					"[DataService] StartSessionAsync returned nil for %s (%d); retrying in %.1fs (%d/%d)",
					player.Name,
					player.UserId,
					delaySec,
					attempt,
					#retryDelays
				)
			)
			task.wait(delaySec)
		end
	end

	if profile ~= nil then
		profile:AddUserId(player.UserId)
		profile.Data = DataMigrations.MigrateProfileData(profile.Data)
		profile:Reconcile()

		local currentVersion = resolveSchemaVersion(profile.Data)
		if currentVersion <= 0 then
			currentVersion = CURRENT_SCHEMA_VERSION
		end
		profile.Data.SchemaVersion = currentVersion
		profile.Data.DataVersion = currentVersion
		profile.Data.Version = currentVersion

		local runtimePlayerData: PlayerData = {
			SchemaVersion = currentVersion,
			DataVersion = currentVersion,
			Version = currentVersion,
			Inventory = deserializeInventory(
				if type(profile.Data.Inventory) == "table" then profile.Data.Inventory else {}
			),
			Equipment = deserializeEquipment(profile.Data.Equipment),
			Stats = deserializeStats(profile.Data.Stats),
			Base = deserializeBase(profile.Data.Base),
			UnlockedBlueprints = deserializeBlueprints(profile.Data.UnlockedBlueprints),
			DefenseLogs = deserializeDefenseLogs(profile.Data.DefenseLogs),
			BaseBlueprints = deserializeBaseBlueprints(profile.Data.BaseBlueprints),
			LastStarterKitAt = if isValidFiniteInteger(profile.Data.LastStarterKitAt)
					and (profile.Data.LastStarterKitAt :: number) >= 0
				then math.floor(profile.Data.LastStarterKitAt :: number)
				else 0,
		}

		if options ~= nil and type(options.ExpectedInventoryHash) == "string" then
			local actualHash =
				ProfileSession.ComputeInventoryHash(runtimePlayerData.Inventory, runtimePlayerData.Equipment)
			if actualHash ~= options.ExpectedInventoryHash then
				warn(
					string.format(
						"[DataService] Anti-dupe inventory hash mismatch for %s (%d): expected=%s actual=%s",
						player.Name,
						player.UserId,
						options.ExpectedInventoryHash,
						actualHash
					)
				)
				profile:EndSession()
				if player.Parent == Players then
					player:Kick("Transfer inventory integrity check failed. Please rejoin.")
				end
				return false, nil
			end
		end

		profile.OnSave:Connect(function()
			syncRuntimeToProfile(profile, runtimePlayerData)
			if #runtimePlayerData.Base.Pieces > 0 then
				task.spawn(registerRaidableBaseByUserId, player.UserId, #runtimePlayerData.Base.Pieces)
			end
		end)

		profile.OnLastSave:Connect(function()
			runBeforeUnload(player, runtimePlayerData)
			syncRuntimeToProfile(profile, runtimePlayerData)
			if #runtimePlayerData.Base.Pieces > 0 then
				task.spawn(registerRaidableBaseByUserId, player.UserId, #runtimePlayerData.Base.Pieces)
			end
		end)

		profile.OnSessionEnd:Connect(function()
			Profiles[player] = nil
			RuntimeData[player] = nil
			unloadedByPlayer[player] = nil
			if player.Parent == Players and not transferringPlayers[player] then
				SecurityService.SetTeleportLock(player, true)
				warn(
					string.format(
						"[DataService] Unexpected OnSessionEnd for %s (%d) - kicking to prevent double session",
						player.Name,
						player.UserId
					)
				)
				player:Kick("Profile session ended - please rejoin.")
			end
		end)

		if player.Parent == Players then
			transferringPlayers[player] = nil
			SecurityService.SetTeleportLock(player, false)
			unloadedByPlayer[player] = false
			Profiles[player] = profile
			RuntimeData[player] = runtimePlayerData
			dataLoadedSignal:Fire(player, runtimePlayerData)
			return true, runtimePlayerData
		else
			profile:EndSession()
			return false, nil
		end
	else
		if player.Parent == Players then
			player:Kick("Failed to load your player data. Please rejoin in a moment.")
		end
		return false, nil
	end
end

local function onPlayerRemoving(player: Player)
	local profile = Profiles[player]
	if profile ~= nil then
		local runtimePlayerData = RuntimeData[player]
		if runtimePlayerData ~= nil then
			runBeforeUnload(player, runtimePlayerData)
			syncRuntimeToProfile(profile, runtimePlayerData)
		end
		profile:EndSession()
	end
	Profiles[player] = nil
	RuntimeData[player] = nil
	unloadedByPlayer[player] = nil
	transferringPlayers[player] = nil
	releasingPlayers[player] = nil
	inBeforeUnload[player] = nil
	SecurityService.SetTeleportLock(player, false)
	if not registerInFlight[player.UserId] then
		lastRegisteredPieceCount[player.UserId] = nil
	end
end

function ProfileSession.IsTransferring(player: Player): boolean
	return transferringPlayers[player] == true
end

function ProfileSession.SetTransferring(player: Player, locked: boolean)
	if locked then
		transferringPlayers[player] = true
	else
		transferringPlayers[player] = nil
	end
	SecurityService.SetTeleportLock(player, locked)
end

function ProfileSession.SetTransferLock(player: Player, locked: boolean)
	ProfileSession.SetTransferring(player, locked)
end

function ProfileSession.IsTransferLocked(player: Player): boolean
	return ProfileSession.IsTransferring(player)
end

function ProfileSession.IsTeleporting(player: Player): boolean
	return ProfileSession.IsTransferring(player)
end

function ProfileSession.ReleaseForTeleport(player: Player): boolean
	if releasingPlayers[player] then
		return false
	end
	local profile = Profiles[player]
	if profile == nil or not profile:IsActive() then
		return false
	end

	releasingPlayers[player] = true
	ProfileSession.SetTransferring(player, true)

	local runtimePlayerData = RuntimeData[player]
	if runtimePlayerData ~= nil then
		runBeforeUnload(player, runtimePlayerData)
		syncRuntimeToProfile(profile, runtimePlayerData)
	end

	local lastSaveStarted = false
	local saveCompleted = false
	local lastSaveConn = profile.OnLastSave:Connect(function()
		lastSaveStarted = true
	end)
	local afterSaveConn = profile.OnAfterSave:Connect(function()
		if lastSaveStarted or not profile:IsActive() then
			saveCompleted = true
		end
	end)

	profile:EndSession()

	local deadline = os.clock() + TELEPORT_RELEASE_TIMEOUT
	while (profile:IsActive() or not saveCompleted) and os.clock() < deadline do
		task.wait(0.05)
	end

	lastSaveConn:Disconnect()
	afterSaveConn:Disconnect()
	releasingPlayers[player] = nil

	if not profile:IsActive() then
		Profiles[player] = nil
		RuntimeData[player] = nil
		unloadedByPlayer[player] = nil
	end

	if not saveCompleted then
		warn(
			string.format(
				"[DataService] ReleaseForTeleport timed out for %s (IsActive=%s)",
				player.Name,
				tostring(profile:IsActive())
			)
		)
	end

	return not profile:IsActive() and saveCompleted
end

function ProfileSession.RestoreAfterFailedTeleport(player: Player): boolean
	releasingPlayers[player] = nil
	inBeforeUnload[player] = nil

	if player.Parent ~= Players then
		ProfileSession.SetTransferring(player, false)
		return false
	end

	local existingProfile = Profiles[player]
	if existingProfile ~= nil and existingProfile:IsActive() then
		ProfileSession.SetTransferring(player, false)
		return true
	end

	transferringPlayers[player] = nil
	local loadedOk = ProfileSession.LoadProfileForPlayer(player, nil)
	if loadedOk and ProfileSession.GetData(player) ~= nil then
		ProfileSession.SetTransferring(player, false)
		return true
	end

	return false
end

function ProfileSession.GetData(player: Player): PlayerData?
	if transferringPlayers[player] and not inBeforeUnload[player] then
		return nil
	end
	local profile = Profiles[player]
	if profile ~= nil and profile:IsActive() then
		return RuntimeData[player]
	end
	return nil
end

ProfileSession.onPlayerRemoving = onPlayerRemoving
ProfileSession.syncRuntimeToProfile = syncRuntimeToProfile

return ProfileSession
