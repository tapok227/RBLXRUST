--!strict

local Frozen = require(script.Parent.Frozen)
local InventoryTypes = require(script.Inventory)
local BaseTypes = require(script.Base)
local CombatTypes = require(script.Combat)
local RaidTypes = require(script.Raid)

export type ItemType = InventoryTypes.ItemType
export type ItemConfig = InventoryTypes.ItemConfig
export type ItemId = InventoryTypes.ItemId
export type Slot = InventoryTypes.Slot
export type InventorySlot = InventoryTypes.InventorySlot
export type Inventory = InventoryTypes.Inventory
export type EquipmentMap = InventoryTypes.EquipmentMap
export type ContainerData = InventoryTypes.ContainerData
export type SurvivalStats = InventoryTypes.SurvivalStats
export type ConsumableConfig = InventoryTypes.ConsumableConfig
export type LootContainerState = InventoryTypes.LootContainerState
export type ItemBatchEntry = InventoryTypes.ItemBatchEntry
export type ToolCategory = InventoryTypes.ToolCategory
export type ToolConfig = InventoryTypes.ToolConfig
export type NodeType = InventoryTypes.NodeType
export type NodeConfig = InventoryTypes.NodeConfig
export type NodeClientState = InventoryTypes.NodeClientState
export type Ingredient = InventoryTypes.Ingredient
export type RecipeConfig = InventoryTypes.RecipeConfig
export type CraftingState = InventoryTypes.CraftingState
export type RecycleOutputEntry = InventoryTypes.RecycleOutputEntry
export type RecyclerState = InventoryTypes.RecyclerState
export type ResearchTableState = InventoryTypes.ResearchTableState
export type ResearchFeedback = InventoryTypes.ResearchFeedback
export type VendorId = InventoryTypes.VendorId
export type VendorOfferMode = InventoryTypes.VendorOfferMode
export type VendorOffer = InventoryTypes.VendorOffer
export type VendorConfig = InventoryTypes.VendorConfig
export type VendorTradeFeedback = InventoryTypes.VendorTradeFeedback

export type BuildPieceType = BaseTypes.BuildPieceType
export type BuildTier = BaseTypes.BuildTier
export type ModuleType = BaseTypes.ModuleType
export type BuildingTier = BaseTypes.BuildingTier
export type BuildPieceCategory = BaseTypes.BuildPieceCategory
export type BuildPieceShape = BaseTypes.BuildPieceShape
export type BuildSocketKind = BaseTypes.BuildSocketKind
export type BuildSocketDef = BaseTypes.BuildSocketDef
export type BuildOverlapBox = BaseTypes.BuildOverlapBox
export type DefenseMountSurface = BaseTypes.DefenseMountSurface
export type DefenseAllowedMount = BaseTypes.DefenseAllowedMount
export type DefenseConfig = BaseTypes.DefenseConfig
export type DefenseUiState = BaseTypes.DefenseUiState
export type SavedBuildPiece = BaseTypes.SavedBuildPiece
export type BaseTier = BaseTypes.BaseTier
export type ToolCupboardStatus = BaseTypes.ToolCupboardStatus
export type DeathGhostPoint = BaseTypes.DeathGhostPoint
export type DefenseLogEntry = BaseTypes.DefenseLogEntry
export type BlueprintPieceEntry = BaseTypes.BlueprintPieceEntry
export type BaseBlueprintSlot = BaseTypes.BaseBlueprintSlot
export type BaseBlueprintSummary = BaseTypes.BaseBlueprintSummary
export type ToolCupboardState = BaseTypes.ToolCupboardState
export type BaseData = BaseTypes.BaseData
export type BuildingBlockData = BaseTypes.BuildingBlockData
export type QuantizedBlock = BaseTypes.QuantizedBlock
export type BaseSnapshot = BaseTypes.BaseSnapshot
export type TCState = BaseTypes.TCState
export type BuildPieceConfig = BaseTypes.BuildPieceConfig
export type BuildTierConfig = BaseTypes.BuildTierConfig

export type WeaponCategory = CombatTypes.WeaponCategory
export type HitZone = CombatTypes.HitZone
export type WeaponConfig = CombatTypes.WeaponConfig
export type AmmoConfig = CombatTypes.AmmoConfig
export type LootDropEntry = CombatTypes.LootDropEntry
export type LootTableConfig = CombatTypes.LootTableConfig
export type WorldEventPayload = CombatTypes.WorldEventPayload
export type ExtractionState = CombatTypes.ExtractionState
export type ExplosiveConfig = CombatTypes.ExplosiveConfig
export type ProjectileConfig = CombatTypes.ProjectileConfig
export type ExplosionParams = CombatTypes.ExplosionParams
export type ExplosionResult = CombatTypes.ExplosionResult
export type NPCKind = CombatTypes.NPCKind
export type NPCBehavior = CombatTypes.NPCBehavior
export type NPCState = CombatTypes.NPCState
export type NPCConfig = CombatTypes.NPCConfig
export type BallisticShotRequest = CombatTypes.BallisticShotRequest
export type BallisticHitResult = CombatTypes.BallisticHitResult
export type ExplosionRequest = CombatTypes.ExplosionRequest

export type RaidTargetInfo = RaidTypes.RaidTargetInfo
export type RaidIntelCard = RaidTypes.RaidIntelCard
export type RaidSessionState = RaidTypes.RaidSessionState
export type TransferReason = RaidTypes.TransferReason
export type TransferPayload = RaidTypes.TransferPayload
export type TransferReceipt = RaidTypes.TransferReceipt
export type RaidIntelPool = RaidTypes.RaidIntelPool
export type RaidHudState = RaidTypes.RaidHudState
export type RaidDefenseReport = RaidTypes.RaidDefenseReport

export type PlayerData = {
	SchemaVersion: number,
	DataVersion: number,
	Version: number,
	Inventory: Inventory,
	Equipment: EquipmentMap,
	Stats: SurvivalStats,
	Base: BaseData,
	UnlockedBlueprints: { [string]: boolean },
	DefenseLogs: { DefenseLogEntry },
	BaseBlueprints: { [string]: BaseBlueprintSlot },
	LastStarterKitAt: number?,
}

export type NetResult<T> = {
	Ok: boolean,
	Data: T?,
	ErrorCode: string?,
	Message: string?,
}

local VALID_MODULE_TYPES: { [string]: boolean } = Frozen.of({
	foundation = true,
	triangle_foundation = true,
	wall = true,
	doorway = true,
	window_wall = true,
	roof = true,
	triangle_floor = true,
	square_stairs = true,
	triangle_stairs = true,
	storage_box = true,
	tool_cupboard = true,
	workbench_1 = true,
	workbench_2 = true,
	workbench_3 = true,
	research_table = true,
	assault_ladder = true,
	barricade = true,
	floor_spikes = true,
	landmine = true,
	shotgun_trap = true,
	auto_turret = true,
	hbhf_sensor = true,
	smart_door = true,
	half_wall = true,
	quarter_wall = true,
	sloped_roof = true,
	floor = true,
	TriangleFoundation = true,
	WindowWall = true,
	TriangleFloor = true,
	SquareStairs = true,
	TriangleStairs = true,
} :: { [string]: boolean })

local VALID_BUILDING_TIERS: { [string]: boolean } = Frozen.of({
	wood = true,
	stone = true,
	metal = true,
	armored = true,
} :: { [string]: boolean })

local VALID_TRANSFER_REASONS: { [string]: boolean } = Frozen.of({
	Extraction = true,
	ReturnToMap = true,
	StartRaid = true,
	RaidReturn = true,
	RaidDefense = true,
} :: { [string]: boolean })

local DEFAULT_MAX_VECTOR_COORD = 1e6

local function isFiniteNumber(val: any): boolean
	return type(val) == "number" and val == val and val ~= math.huge and val ~= -math.huge
end

local function isValidInteger(val: any, minVal: number?, maxVal: number?): boolean
	if not isFiniteNumber(val) then
		return false
	end
	local num = val :: number
	if num % 1 ~= 0 then
		return false
	end
	if minVal ~= nil and num < minVal then
		return false
	end
	if maxVal ~= nil and num > maxVal then
		return false
	end
	return true
end

local function isValidString(val: any, minLen: number?, maxLen: number?): boolean
	if type(val) ~= "string" then
		return false
	end
	local len = string.len(val :: string)
	if minLen ~= nil and len < minLen then
		return false
	end
	if maxLen ~= nil and len > maxLen then
		return false
	end
	return true
end

local function isValidVector3(val: any, maxAbs: number?): boolean
	if typeof(val) ~= "Vector3" then
		return false
	end
	local v = val :: Vector3
	if not (isFiniteNumber(v.X) and isFiniteNumber(v.Y) and isFiniteNumber(v.Z)) then
		return false
	end
	local limit = maxAbs or DEFAULT_MAX_VECTOR_COORD
	return math.abs(v.X) <= limit and math.abs(v.Y) <= limit and math.abs(v.Z) <= limit
end

local function isValidInventorySlot(val: any): boolean
	if type(val) ~= "table" then
		return false
	end
	if not isValidString(val.Id, 1, 64) then
		return false
	end
	if not isValidInteger(val.Count, 1, 1000000) then
		return false
	end
	return true
end

local Types = {
	INVENTORY_SIZE = 30,
	HOTBAR_SIZE = 6,
	HANDS_POWER = 5,
	HANDS_COOLDOWN = 0.8,
	BASE_TOOL_MULTIPLIER = 1.0,
	MAX_GATHER_DISTANCE_SERVER = 14,
	MAX_GATHER_DISTANCE_CLIENT = 12,
	MAX_HEALTH = 100,
	MAX_HUNGER = 100,
	MAX_THIRST = 100,
	RESPAWN_HEALTH = 100,
	RESPAWN_HUNGER = 80,
	RESPAWN_THIRST = 80,
	SURVIVAL_TICK_INTERVAL = 2.0,
	MAX_LOOT_DISTANCE = 14,
	LOOT_CONTAINER_LIFETIME = 300,
	MAX_ATTACK_ORIGIN_OFFSET = 8,
	MAX_EXPLOSIVE_PLACE_DISTANCE = 12,
	RAID_DURATION = 300,
	CURRENT_SCHEMA_VERSION = 10,
	CURRENT_DATA_VERSION = 10,
	PING_DISTANCE_TOLERANCE = 2,
	MAX_BUILD_DISTANCE = 20,
	MAX_RAID_TERMINAL_DISTANCE = 24,
	MAX_PROJECTILE_LIFETIME = 10,
	MAX_ACTIVE_PROJECTILES_PER_PLAYER = 6,
	MAX_ACTIVE_BULLETS_PER_PLAYER = 32,
	MAX_PELLETS_PER_SHOT = 12,
	BULLET_BASE_GRAVITY = 196.2,
}

function Types.IsFiniteNumber(val: any): boolean
	return isFiniteNumber(val)
end

function Types.IsValidInteger(val: any, minVal: number?, maxVal: number?): boolean
	return isValidInteger(val, minVal, maxVal)
end

function Types.IsValidString(val: any, minLen: number?, maxLen: number?): boolean
	return isValidString(val, minLen, maxLen)
end

function Types.IsValidVector3(val: any, maxAbs: number?): boolean
	return isValidVector3(val, maxAbs)
end

function Types.IsValidInventorySlot(val: any): boolean
	return isValidInventorySlot(val)
end

function Types.IsValidModuleType(val: any): boolean
	return type(val) == "string" and VALID_MODULE_TYPES[val :: string] == true
end

function Types.IsValidBuildingTier(val: any): boolean
	return type(val) == "string" and VALID_BUILDING_TIERS[val :: string] == true
end

function Types.IsValidShotRequest(val: any): boolean
	if type(val) ~= "table" then
		return false
	end
	if val.Damage ~= nil or val.Multiplier ~= nil or val.HitboxMultiplier ~= nil or val.HeadshotMultiplier ~= nil then
		return false
	end
	if not isValidVector3(val.Origin) or not isValidVector3(val.Direction) then
		return false
	end
	local dir = val.Direction :: Vector3
	if not isFiniteNumber(dir.Magnitude) or dir.Magnitude <= 0.01 then
		return false
	end
	if val.ChargeRatio ~= nil then
		if
			not isFiniteNumber(val.ChargeRatio)
			or (val.ChargeRatio :: number) < 0
			or (val.ChargeRatio :: number) > 1
		then
			return false
		end
	end
	if val.WeaponId ~= nil and not isValidString(val.WeaponId, 1, 64) then
		return false
	end
	if val.ClientTime ~= nil and (not isFiniteNumber(val.ClientTime) or (val.ClientTime :: number) < 0) then
		return false
	end
	if
		val.ClientTimestamp ~= nil and (not isFiniteNumber(val.ClientTimestamp) or (val.ClientTimestamp :: number) < 0)
	then
		return false
	end
	if val.TargetInstance ~= nil and typeof(val.TargetInstance) ~= "Instance" then
		return false
	end
	return true
end

function Types.IsValidExplosionRequest(val: any): boolean
	if type(val) ~= "table" then
		return false
	end
	if not isValidString(val.TargetUid, 1, 64) then
		return false
	end
	if not isValidVector3(val.HitPosition) then
		return false
	end
	if val.ExplosiveId ~= nil and not isValidString(val.ExplosiveId, 1, 64) then
		return false
	end
	return true
end

function Types.IsValidTransferPayload(val: any): boolean
	if type(val) ~= "table" then
		return false
	end
	if not isValidString(val.TransferId, 1, 64) then
		return false
	end
	if not isValidInteger(val.UserId, 1) then
		return false
	end
	if type(val.Reason) ~= "string" or VALID_TRANSFER_REASONS[val.Reason :: string] ~= true then
		return false
	end
	if not isValidInteger(val.SourcePlaceId, 0) or not isValidInteger(val.TargetPlaceId, 0) then
		return false
	end
	if not isFiniteNumber(val.IssuedAt) or (val.IssuedAt :: number) < 0 then
		return false
	end
	if val.TargetBaseUserId ~= nil and not isValidInteger(val.TargetBaseUserId) then
		return false
	end
	if val.MapKey ~= nil and not isValidString(val.MapKey, 1, 64) then
		return false
	end
	if val.InventoryHash ~= nil and not isValidString(val.InventoryHash, 1, 64) then
		return false
	end
	if val.LootItems ~= nil then
		if type(val.LootItems) ~= "table" then
			return false
		end
		for idx, item in val.LootItems do
			if not isValidInteger(idx, 1, 256) or not isValidInventorySlot(item) then
				return false
			end
		end
	end
	return true
end

function Types.IsValidBuildPlaceArgs(pieceType: any, position: any, rotY: any): boolean
	if not Types.IsValidModuleType(pieceType) then
		return false
	end
	if not isValidVector3(position) then
		return false
	end
	if not isFiniteNumber(rotY) then
		return false
	end
	return true
end

return Types
