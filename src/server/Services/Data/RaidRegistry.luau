--!strict
-- Вынесено из DataService.luau (фаза 2 REFACTOR_PLAN). Тела функций перенесены без изменений.
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Config = require(ReplicatedStorage.Shared.Config)
local DataState = require(ServerScriptService.Server.Services.Data.DataState)
local Serialization = require(ServerScriptService.Server.Services.Data.Serialization)
local BaseSerialization = require(ServerScriptService.Server.Services.Data.BaseSerialization)
local DataMigrations = require(ServerScriptService.Server.Services.Data.Migrations)

type BaseData = Types.BaseData
type RaidTargetInfo = Types.RaidTargetInfo
type RaidDefenseReport = Types.RaidDefenseReport

local MAX_SAVED_DEFENSE_REPORTS = DataState.MAX_SAVED_DEFENSE_REPORTS
local MOCK_RAID_TARGET_USER_ID = DataState.MOCK_RAID_TARGET_USER_ID
local PlayerStore = DataState.PlayerStore
local RuntimeData = DataState.RuntimeData
local lastRegisteredPieceCount = DataState.lastRegisteredPieceCount
local registerInFlight = DataState.registerInFlight
local isValidFiniteInteger = Serialization.isValidFiniteInteger
local deserializeBase = BaseSerialization.deserializeBase

local RaidRegistry = {}

local RAIDABLE_BASES_STORE_NAME = "RaidableBases_v1"
local DEFENSE_REPORTS_STORE_NAME = "RaidDefenseReports_v1"

local MAX_NAME_CACHE_ENTRIES = 256

local PRESET_RAID_TARGETS: { { UserId: number, DisplayName: string, PieceCount: number, BaseTier: number } } = {
	{
		UserId = MOCK_RAID_TARGET_USER_ID,
		DisplayName = "Outpost Alpha (Tier 1)",
		PieceCount = 13,
		BaseTier = 1,
	},
	{
		UserId = -1011,
		DisplayName = "Timber Cabin (Tier 1)",
		PieceCount = 11,
		BaseTier = 1,
	},
	{
		UserId = -1021,
		DisplayName = "Quarry Watchpost (Tier 1)",
		PieceCount = 14,
		BaseTier = 1,
	},
	{
		UserId = -1002,
		DisplayName = "Steel Bunker (Tier 2)",
		PieceCount = 22,
		BaseTier = 2,
	},
	{
		UserId = -1012,
		DisplayName = "Scrap Compound (Tier 2)",
		PieceCount = 20,
		BaseTier = 2,
	},
	{
		UserId = -1022,
		DisplayName = "Iron Depot (Tier 2)",
		PieceCount = 24,
		BaseTier = 2,
	},
	{
		UserId = -1003,
		DisplayName = "Armored Citadel (Tier 3)",
		PieceCount = 24,
		BaseTier = 3,
	},
	{
		UserId = -1013,
		DisplayName = "Titan Bastion (Tier 3)",
		PieceCount = 26,
		BaseTier = 3,
	},
	{
		UserId = -1023,
		DisplayName = "Cobalt Vault (Tier 3)",
		PieceCount = 25,
		BaseTier = 3,
	},
}

local nameCache: { [number]: string } = {}
local nameCacheCount = 0

local raidableBasesStore: OrderedDataStore? = nil
local defenseReportsStore: DataStore? = nil
local pendingDefenseReports: { [number]: { RaidDefenseReport } } = {}

local function getRaidableBasesStore(): OrderedDataStore?
	if raidableBasesStore ~= nil then
		return raidableBasesStore
	end
	local ok, store = pcall(function()
		return DataStoreService:GetOrderedDataStore(RAIDABLE_BASES_STORE_NAME)
	end)
	if ok and store ~= nil then
		raidableBasesStore = store
		return store
	end
	return nil
end

local function registerRaidableBaseByUserId(userId: number, pieceCount: number)
	if not isValidFiniteInteger(userId) or userId <= 0 then
		return
	end
	if not isValidFiniteInteger(pieceCount) or pieceCount <= 0 then
		return
	end
	local count = math.floor(pieceCount)
	if lastRegisteredPieceCount[userId] == count or registerInFlight[userId] then
		return
	end

	local store = getRaidableBasesStore()
	if store == nil then
		return
	end

	registerInFlight[userId] = true
	local ok, err = pcall(function()
		store:SetAsync(tostring(userId), count)
	end)
	registerInFlight[userId] = nil
	if ok then
		lastRegisteredPieceCount[userId] = count
	elseif not RunService:IsStudio() then
		warn(string.format("[DataService] Failed to register raidable base for %d: %s", userId, tostring(err)))
	end
end

local function cacheDisplayName(userId: number, displayName: string)
	if nameCache[userId] == nil then
		if nameCacheCount >= MAX_NAME_CACHE_ENTRIES then
			table.clear(nameCache)
			nameCacheCount = 0
		end
		nameCacheCount += 1
	end
	nameCache[userId] = displayName
end

local function resolveDisplayName(userId: number): string
	local cached = nameCache[userId]
	if cached ~= nil then
		return cached
	end

	local online = Players:GetPlayerByUserId(userId)
	if online ~= nil then
		cacheDisplayName(userId, online.DisplayName)
		return online.DisplayName
	end

	local ok, fetched = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	if ok and type(fetched) == "string" and #fetched > 0 then
		cacheDisplayName(userId, fetched)
		return fetched
	end

	return string.format("Player_%d", userId)
end

function RaidRegistry.GetPresetTier(targetUserId: number): number?
	for _, preset in PRESET_RAID_TARGETS do
		if preset.UserId == targetUserId then
			return preset.BaseTier
		end
	end
	return nil
end

function RaidRegistry.GetPresetDisplayName(targetUserId: number): string?
	for _, preset in PRESET_RAID_TARGETS do
		if preset.UserId == targetUserId then
			return preset.DisplayName
		end
	end
	return nil
end

function RaidRegistry.GetPresetTargets(): { { UserId: number, DisplayName: string, PieceCount: number, BaseTier: number } }
	return PRESET_RAID_TARGETS
end

local function buildPresetTargetInfo(
	preset: { UserId: number, DisplayName: string, PieceCount: number, BaseTier: number }
): RaidTargetInfo
	local tierCfg = Config.Raid.Tiers[preset.BaseTier]
	return {
		UserId = preset.UserId,
		DisplayName = preset.DisplayName,
		PieceCount = preset.PieceCount,
		BaseTier = preset.BaseTier,
		DangerLabel = if tierCfg ~= nil then tierCfg.DangerLabel else "Unknown",
		RewardLabel = if tierCfg ~= nil then tierCfg.RewardLabel else "Loot",
		LaunchCost = if tierCfg ~= nil then tierCfg.LaunchCost else nil,
		IsPreset = true,
	}
end

local function getDefenseReportsStore(): DataStore?
	if defenseReportsStore ~= nil then
		return defenseReportsStore
	end
	local ok, store = pcall(function()
		return DataStoreService:GetDataStore(DEFENSE_REPORTS_STORE_NAME)
	end)
	if ok and store ~= nil then
		defenseReportsStore = store
		return store
	end
	return nil
end

function RaidRegistry.RecordRaidDefenseReport(targetUserId: number, report: RaidDefenseReport)
	if not isValidFiniteInteger(targetUserId) then
		return
	end
	local list = pendingDefenseReports[targetUserId]
	if list == nil then
		list = {}
		pendingDefenseReports[targetUserId] = list
	end
	table.insert(list, report)
	while #list > MAX_SAVED_DEFENSE_REPORTS do
		table.remove(list, 1)
	end

	if targetUserId > 0 and not RunService:IsStudio() then
		local store = getDefenseReportsStore()
		if store ~= nil then
			local key = string.format("Reports_%d", math.floor(targetUserId))
			pcall(function()
				store:UpdateAsync(key, function(currentAny: any)
					local current: { any } = if type(currentAny) == "table" then currentAny else {}
					table.insert(current, report)
					while #current > MAX_SAVED_DEFENSE_REPORTS do
						table.remove(current, 1)
					end
					return current
				end)
			end)
		end
	end
end

function RaidRegistry.ConsumeDefenseReports(player: Player): { RaidDefenseReport }
	local userId = player.UserId
	local collected: { RaidDefenseReport } = {}
	local memList = pendingDefenseReports[userId]
	if memList ~= nil then
		for _, r in memList do
			table.insert(collected, r)
		end
		pendingDefenseReports[userId] = nil
	end

	if userId > 0 and not RunService:IsStudio() then
		local store = getDefenseReportsStore()
		if store ~= nil then
			local key = string.format("Reports_%d", userId)
			local ok, storedAny = pcall(function()
				return store:GetAsync(key)
			end)
			if ok and type(storedAny) == "table" and #storedAny > 0 then
				for _, entry in storedAny do
					if type(entry) == "table" and type(entry.RaiderName) == "string" then
						table.insert(collected, entry :: RaidDefenseReport)
					end
				end
				pcall(function()
					store:RemoveAsync(key)
				end)
			end
		end
	end

	return collected
end

function RaidRegistry.GetRaidTargets(excludeUserId: number, limit: number): { RaidTargetInfo }
	local clampedLimit = if isValidFiniteInteger(limit) then math.clamp(math.floor(limit), 1, 20) else 10
	local targets: { RaidTargetInfo } = {}
	local tierCovered: { [number]: boolean } = {}

	local store = getRaidableBasesStore()
	if store ~= nil then
		local ok, pageEntries = pcall(function()
			local pages = store:GetSortedAsync(false, math.min(clampedLimit + 5, 50))
			return pages:GetCurrentPage()
		end)
		if ok and type(pageEntries) == "table" then
			for _, entry in pageEntries do
				if #targets >= clampedLimit then
					break
				end
				if type(entry) ~= "table" then
					continue
				end
				local userId = tonumber(entry.key)
				local pieceCount = entry.value
				if
					userId ~= nil
					and isValidFiniteInteger(userId)
					and userId > 0
					and userId ~= excludeUserId
					and isValidFiniteInteger(pieceCount)
					and pieceCount > 0
				then
					local intUserId = math.floor(userId)
					local onlineTarget = Players:GetPlayerByUserId(intUserId)
					local onlineData = if onlineTarget ~= nil then RuntimeData[onlineTarget] else nil
					local rawTier = if onlineData ~= nil then onlineData.Base.BaseTier else 1
					if onlineData == nil then
						local snap = RaidRegistry.LoadBaseSnapshot(intUserId)
						if snap ~= nil and snap.BaseTier > 0 then
							rawTier = snap.BaseTier
						end
					end
					local targetTier = math.clamp(math.floor(rawTier), 1, 3)
					local tierCfg = Config.Raid.Tiers[targetTier]
					tierCovered[targetTier] = true
					table.insert(targets, {
						UserId = intUserId,
						DisplayName = resolveDisplayName(intUserId),
						PieceCount = math.floor(pieceCount),
						BaseTier = targetTier,
						DangerLabel = if tierCfg ~= nil then tierCfg.DangerLabel else "Unknown",
						RewardLabel = if tierCfg ~= nil then tierCfg.RewardLabel else "Loot",
						LaunchCost = if tierCfg ~= nil then tierCfg.LaunchCost else nil,
						IsPreset = false,
					})
				end
			end
		end
	end

	for _, preset in PRESET_RAID_TARGETS do
		if #targets >= clampedLimit then
			break
		end
		if RunService:IsStudio() or not tierCovered[preset.BaseTier] then
			table.insert(targets, buildPresetTargetInfo(preset))
		end
	end

	return targets
end

function RaidRegistry.LoadBaseSnapshot(targetUserId: number): BaseData?
	if not isValidFiniteInteger(targetUserId) or targetUserId <= 0 then
		return nil
	end

	local profileKey = string.format("Player_%d", math.floor(targetUserId))
	local ok, viewProfile = pcall(function()
		return PlayerStore:GetAsync(profileKey)
	end)
	if not ok or viewProfile == nil then
		return nil
	end

	local rawData = (viewProfile :: any).Data
	if type(rawData) ~= "table" then
		return nil
	end

	local migrated = DataMigrations.MigrateProfileData(rawData)
	return deserializeBase(migrated.Base)
end

RaidRegistry.registerRaidableBaseByUserId = registerRaidableBaseByUserId

return RaidRegistry
