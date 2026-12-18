--!strict
-- Вынесено из DataService.luau (фаза 2 REFACTOR_PLAN). Тела функций перенесены без изменений.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local DataState = require(ServerScriptService.Server.Services.Data.DataState)
local Serialization = require(ServerScriptService.Server.Services.Data.Serialization)
local BaseSerialization = require(ServerScriptService.Server.Services.Data.BaseSerialization)

local CURRENT_SCHEMA_VERSION = DataState.CURRENT_SCHEMA_VERSION
local deepCloneValue = DataState.deepCloneValue
local deserializeBlueprints = Serialization.deserializeBlueprints
local deserializeDefenseLogs = Serialization.deserializeDefenseLogs
local deserializeEquipment = Serialization.deserializeEquipment
local isValidFiniteInteger = Serialization.isValidFiniteInteger
local isValidMountSurface = Serialization.isValidMountSurface
local sanitizeStat = Serialization.sanitizeStat
local deserializeBase = BaseSerialization.deserializeBase
local deserializeBaseBlueprints = BaseSerialization.deserializeBaseBlueprints
local serializeBase = BaseSerialization.serializeBase
local serializeBaseBlueprints = BaseSerialization.serializeBaseBlueprints

local DataMigrations = {}

local function resolveSchemaVersion(data: { [string]: any }): number
	if
		type(data.SchemaVersion) == "number"
		and SecurityService.IsFiniteNumber(data.SchemaVersion)
		and data.SchemaVersion >= 0
	then
		return math.floor(data.SchemaVersion)
	end
	if
		type(data.DataVersion) == "number"
		and SecurityService.IsFiniteNumber(data.DataVersion)
		and data.DataVersion >= 0
	then
		return math.floor(data.DataVersion)
	end
	if type(data.Version) == "number" and SecurityService.IsFiniteNumber(data.Version) and data.Version >= 1 then
		return math.floor(data.Version)
	end
	return 0
end

local Migrations: { [number]: (data: { [string]: any }) -> () } = {
	-- v0 -> v1: initial schema (Inventory, Stats, Base)
	[1] = function(data: { [string]: any })
		if type(data.Inventory) ~= "table" then
			data.Inventory = {}
		end
		if type(data.Stats) ~= "table" then
			data.Stats = {
				Health = Types.MAX_HEALTH,
				Hunger = Types.MAX_HUNGER,
				Thirst = Types.MAX_THIRST,
			}
		else
			if not SecurityService.IsFiniteNumber(data.Stats.Health) then
				data.Stats.Health = Types.MAX_HEALTH
			end
			if not SecurityService.IsFiniteNumber(data.Stats.Hunger) then
				data.Stats.Hunger = Types.MAX_HUNGER
			end
			if not SecurityService.IsFiniteNumber(data.Stats.Thirst) then
				data.Stats.Thirst = Types.MAX_THIRST
			end
		end
		if type(data.Base) ~= "table" then
			data.Base = { Pieces = {}, BaseTier = 0, LastUpkeepTimestamp = 0 }
		elseif type(data.Base.Pieces) ~= "table" then
			data.Base.Pieces = {}
		end
	end,

	-- v1 -> v2: GridX/GridY/GridZ -> PosX/PosY/PosZ, RotY 30-deg step, ParentUid, canonical piece types
	[2] = function(data: { [string]: any })
		if type(data.Base) == "table" and type(data.Base.Pieces) == "table" then
			for _, rawPiece in data.Base.Pieces do
				if type(rawPiece) == "table" and type(rawPiece.PieceType) == "string" then
					local canonicalType = BuildingGeometry.CanonicalPieceType(rawPiece.PieceType)
					rawPiece.PieceType = canonicalType

					local hasPos = SecurityService.IsFiniteNumber(rawPiece.PosX)
						and SecurityService.IsFiniteNumber(rawPiece.PosY)
						and SecurityService.IsFiniteNumber(rawPiece.PosZ)
					if not hasPos then
						local gx = if isValidFiniteInteger(rawPiece.GridX) then rawPiece.GridX :: number else 0
						local gy = if isValidFiniteInteger(rawPiece.GridY) then rawPiece.GridY :: number else 0
						local gz = if isValidFiniteInteger(rawPiece.GridZ) then rawPiece.GridZ :: number else 0
						local legacyRot = if SecurityService.IsFiniteNumber(rawPiece.RotY)
							then rawPiece.RotY :: number
							else 0
						local legacyCF = BuildingGeometry.ConvertLegacyGridPiece(canonicalType, gx, gy, gz, legacyRot)
						rawPiece.PosX = legacyCF.Position.X
						rawPiece.PosY = legacyCF.Position.Y
						rawPiece.PosZ = legacyCF.Position.Z
						rawPiece.RotY = BuildingGeometry.QuantizeYaw30(BuildingGeometry.ExtractYawDegrees(legacyCF))
					else
						local curRot = if SecurityService.IsFiniteNumber(rawPiece.RotY)
							then rawPiece.RotY :: number
							else 0
						rawPiece.RotY = BuildingGeometry.QuantizeYaw30(curRot)
					end

					rawPiece.GridX = nil
					rawPiece.GridY = nil
					rawPiece.GridZ = nil

					if rawPiece.ParentUid == nil and type(rawPiece.AnchorUid) == "string" then
						rawPiece.ParentUid = rawPiece.AnchorUid
					elseif rawPiece.AnchorUid == nil and type(rawPiece.ParentUid) == "string" then
						rawPiece.AnchorUid = rawPiece.ParentUid
					end
				end
			end
		end
	end,

	-- v2 -> v3: BaseTier and LastUpkeepTimestamp for Tool Cupboard & Decay
	[3] = function(data: { [string]: any })
		if type(data.Base) ~= "table" then
			data.Base = { Pieces = {}, BaseTier = 0, LastUpkeepTimestamp = os.time() }
		else
			if type(data.Base.Pieces) ~= "table" then
				data.Base.Pieces = {}
			end
			if not isValidFiniteInteger(data.Base.BaseTier) then
				data.Base.BaseTier = 0
			else
				data.Base.BaseTier = math.clamp(math.floor(data.Base.BaseTier :: number), 0, 3)
			end
			if
				not isValidFiniteInteger(data.Base.LastUpkeepTimestamp)
				or (data.Base.LastUpkeepTimestamp :: number) < 0
			then
				data.Base.LastUpkeepTimestamp = os.time()
			end
		end
	end,

	-- v3 -> v4: Defense system support (MountSurface + Defense ammo storage)
	[4] = function(data: { [string]: any })
		if type(data.Base) == "table" and type(data.Base.Pieces) == "table" then
			for _, rawPiece in data.Base.Pieces do
				if type(rawPiece) == "table" and type(rawPiece.PieceType) == "string" then
					local canonical = BuildingGeometry.CanonicalPieceType(rawPiece.PieceType)
					rawPiece.PieceType = canonical
					local pCfg = BuildingConfig.Pieces[canonical]
					if pCfg ~= nil and pCfg.IsDefense == true then
						if not isValidMountSurface(rawPiece.MountSurface) then
							rawPiece.MountSurface = if pCfg.AllowedMount == "WallOrCeiling" then "Wall" else "Floor"
						end
						if pCfg.StorageSlots ~= nil and type(rawPiece.Storage) ~= "table" then
							rawPiece.Storage = {}
						end
					end
				end
			end
		end
	end,

	-- v4 -> v5: Blueprint system (UnlockedBlueprints)
	[5] = function(data: { [string]: any })
		data.UnlockedBlueprints = deserializeBlueprints(data.UnlockedBlueprints)
	end,

	-- v5 -> v6: WellFed timer stats, DefenseLogs, LastStarterKitAt
	[6] = function(data: { [string]: any })
		if type(data.Stats) ~= "table" then
			data.Stats = {
				Health = Types.MAX_HEALTH,
				Hunger = Types.MAX_HUNGER,
				Thirst = Types.MAX_THIRST,
				WellFedEndTime = 0,
				WellFedStaminaMult = 1.0,
			}
		else
			if not isValidFiniteInteger(data.Stats.WellFedEndTime) or (data.Stats.WellFedEndTime :: number) < 0 then
				data.Stats.WellFedEndTime = 0
			end
			data.Stats.WellFedStaminaMult = sanitizeStat(data.Stats.WellFedStaminaMult, 1.0, 1.0, 2.0)
		end
		data.DefenseLogs = deserializeDefenseLogs(data.DefenseLogs)
		if not isValidFiniteInteger(data.LastStarterKitAt) or (data.LastStarterKitAt :: number) < 0 then
			data.LastStarterKitAt = 0
		else
			data.LastStarterKitAt = math.floor(data.LastStarterKitAt :: number)
		end
	end,

	-- v6 -> v7: BaseBlueprints, preserving existing Base.Pieces without loss
	[7] = function(data: { [string]: any })
		data.BaseBlueprints = deserializeBaseBlueprints(data.BaseBlueprints)
	end,

	-- v7 -> v8: Explicit SchemaVersion & Equipment map
	[8] = function(data: { [string]: any })
		data.Equipment = deserializeEquipment(data.Equipment)
	end,

	-- v8 -> v9: Binary buffer serialization for Base & BaseBlueprints
	[9] = function(data: { [string]: any })
		data.Base = serializeBase(deserializeBase(data.Base))
		data.BaseBlueprints = serializeBaseBlueprints(deserializeBaseBlueprints(data.BaseBlueprints))
	end,

	-- v9 -> v10: необязательный Slot.Mag (патроны в магазине огнестрела). У старых слотов его нет = пустой магазин;
	-- проверку значения делает Serialization.deserializeInventory (MagazineMath.SanitizeRounds).
	[10] = function(_data: { [string]: any }) end,
}

DataMigrations.Migrations = table.freeze(Migrations)

function DataMigrations.MigrateProfileData(rawData: { [string]: any }): { [string]: any }
	local data: { [string]: any } = if type(rawData) == "table" then deepCloneValue(rawData) else {}

	local currentVersion = resolveSchemaVersion(data)
	if currentVersion > CURRENT_SCHEMA_VERSION then
		warn(
			string.format(
				"[DataService] Profile schema version %d is newer than CURRENT_SCHEMA_VERSION %d; skipping downgrade",
				currentVersion,
				CURRENT_SCHEMA_VERSION
			)
		)
		data.SchemaVersion = currentVersion
		data.DataVersion = currentVersion
		data.Version = currentVersion
		return data
	end

	for targetVersion = currentVersion + 1, CURRENT_SCHEMA_VERSION do
		local migrateFn = Migrations[targetVersion]
		if migrateFn ~= nil then
			migrateFn(data)
		end
		currentVersion = targetVersion
	end

	data.SchemaVersion = currentVersion
	data.DataVersion = currentVersion
	data.Version = currentVersion
	return data
end

DataMigrations.resolveSchemaVersion = resolveSchemaVersion

return DataMigrations
