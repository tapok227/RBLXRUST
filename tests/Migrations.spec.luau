--!nocheck
-- Data/Migrations: MigrateProfileData from legacy shapes to CURRENT_SCHEMA_VERSION.
return function(T)
	T.h:mock("ServerScriptService.Server.Vendor.ProfileStore", T.h.Stub)
	local M = T.h:require("ServerScriptService.Server.Services.Data.Migrations")
	local Types = T.h:require("ReplicatedStorage.Shared.Types")
	local BaseSerializer = T.h:require("ReplicatedStorage.Shared.BaseSerializer")
	local Common = T.h:require("ReplicatedStorage.Shared.BuildingGeometry.Common")
	local CURRENT = Types.CURRENT_SCHEMA_VERSION

	T.test("schema version resolution order", function()
		T.eq(M.resolveSchemaVersion({ SchemaVersion = 4, DataVersion = 2, Version = 1 }), 4)
		T.eq(M.resolveSchemaVersion({ DataVersion = 3.7, Version = 1 }), 3)
		T.eq(M.resolveSchemaVersion({ Version = 2 }), 2)
		T.eq(M.resolveSchemaVersion({ SchemaVersion = 0 / 0 }), 0)
		T.eq(M.resolveSchemaVersion({}), 0)
	end)

	T.test("empty / non-table profile migrates to a full current schema", function()
		for _, raw in { {}, "garbage" } do
			local data = M.MigrateProfileData(raw)
			T.eq(data.SchemaVersion, CURRENT)
			T.eq(data.DataVersion, CURRENT)
			T.eq(data.Version, CURRENT)
			T.eq(data.Stats.Health, Types.MAX_HEALTH)
			T.eq(data.Stats.WellFedEndTime, 0)
			T.eq(type(data.Inventory), "table")
			T.eq(type(data.Base), "table")
			T.eq(data.Base.SerializedBlocks, "")
			T.eq(type(data.UnlockedBlueprints), "table")
			T.eq(type(data.BaseBlueprints), "table")
			T.eq(type(data.Equipment), "table")
			T.eq(type(data.DefenseLogs), "table")
		end
	end)

	T.test("v0: invalid stats are repaired, valid ones kept", function()
		local data = M.MigrateProfileData({ Stats = { Health = 0 / 0, Hunger = 40, Thirst = math.huge } })
		T.eq(data.Stats.Health, Types.MAX_HEALTH)
		T.eq(data.Stats.Hunger, 40)
		T.eq(data.Stats.Thirst, Types.MAX_THIRST)
	end)

	T.test("v1 grid pieces become packed world pieces", function()
		local raw = {
			Version = 1,
			Base = {
				BaseTier = 7,
				LastUpkeepTimestamp = 1000,
				Pieces = {
					{
						Uid = "a",
						PieceType = "TriangleFoundation",
						Tier = "stone",
						GridX = 1,
						GridY = 0,
						GridZ = 2,
						RotY = 95,
					},
				},
			},
		}
		local data = M.MigrateProfileData(raw)
		T.eq(data.Base.BaseTier, 3, "BaseTier clamped")
		T.eq(data.Base.LastUpkeepTimestamp, 1000)
		T.truthy(#data.Base.SerializedBlocks > 0, "SerializedBlocks")
		local ok, pieces = BaseSerializer.DeserializeBase(data.Base.SerializedBlocks)
		T.truthy(ok, tostring(pieces))
		T.eq(#pieces, 1)
		T.eq(pieces[1].PieceType, "triangle_foundation")
		T.eq(pieces[1].Tier, "stone")
		T.near(pieces[1].PosX, Common.GRID_SIZE * 1, 0.25)
		T.near(pieces[1].PosZ, Common.GRID_SIZE * 2, 0.25)
		T.eq(pieces[1].RotY, 90, "RotY snapped to 30")
		T.eq(raw.Base.Pieces[1].GridX, 1, "input is not mutated")
	end)

	T.test("defense pieces get a default mount surface", function()
		local data = M.MigrateProfileData({
			Version = 3,
			Base = { Pieces = { { Uid = "t", PieceType = "auto_turret", PosX = 0, PosY = 0, PosZ = 0, RotY = 0 } } },
		})
		local ok, pieces = BaseSerializer.DeserializeBase(data.Base.SerializedBlocks)
		T.truthy(ok, tostring(pieces))
		T.truthy(
			pieces[1].MountSurface == "Floor" or pieces[1].MountSurface == "Wall",
			tostring(pieces[1].MountSurface)
		)
	end)

	T.test("migration is idempotent", function()
		local once = M.MigrateProfileData({
			Version = 1,
			Base = {
				LastUpkeepTimestamp = 5,
				Pieces = { { Uid = "a", PieceType = "foundation", GridX = 0, GridY = 0, GridZ = 0 } },
			},
		})
		local twice = M.MigrateProfileData(once)
		T.deepEq(twice, once)
	end)

	T.test("newer schema is never downgraded (warns)", function()
		local data = T.h:silenceWarn(M.MigrateProfileData, { SchemaVersion = CURRENT + 5, Custom = 1 })
		T.eq(data.SchemaVersion, CURRENT + 5)
		T.eq(data.Custom, 1)
		T.eq(T.h.warnCount, 1)
	end)
end
