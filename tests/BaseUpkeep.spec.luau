--!nocheck
-- Base/BaseUpkeep: pure upkeep / tier / TC storage calculations (runtime services are stubbed).
local SERVICES = {
	"BuildingValidator",
	"CreativeService",
	"DataService",
	"DefenseService",
	"InventoryService",
	"LootService",
}

local function piece(pieceType: string, tier: string, extra)
	local p = { Uid = pieceType .. tier, PieceType = pieceType, Tier = tier, PosX = 0, PosY = 0, PosZ = 0, RotY = 0 }
	for k, v in extra or {} do
		p[k] = v
	end
	return p
end

return function(T)
	for _, name in SERVICES do
		T.h:mock("ServerScriptService.Server.Services." .. name, T.h.Stub)
	end
	local U = T.h:require("ServerScriptService.Server.Services.Base.BaseUpkeep")
	local Config = T.h:require("ReplicatedStorage.Shared.Config")
	local resByTier = Config.Upkeep.ResourceByBuildTier
	local costByTier = Config.Upkeep.HourlyCostPerPiece
	local prog = Config.BaseProgression

	T.test("hourly upkeep sums per resource, skips non-upgradeable pieces", function()
		local upkeep = U.ComputeHourlyUpkeep({
			piece("foundation", "stone"),
			piece("wall", "stone"),
			piece("wall", "wood"),
			piece("storage_box", "wood"),
		})
		local expected = {}
		for _, tier in { "stone", "stone", "wood" } do
			local res, rate = resByTier[tier], costByTier[tier]
			if res ~= nil and rate ~= nil and rate > 0 then
				expected[res] = (expected[res] or 0) + rate
			end
		end
		T.deepEq(upkeep, expected)
		T.deepEq(U.ComputeHourlyUpkeep({}), {})
	end)

	T.test("TC lookup and storage totals", function()
		local tc = piece("tool_cupboard", "wood", {
			Storage = {
				["1"] = { Id = "wood", Count = 30 },
				["2"] = { Id = "wood", Count = 5.9 },
				["3"] = { Id = "stone", Count = 0 },
			},
		})
		T.eq(U.FindToolCupboardPiece({ piece("wall", "wood"), tc }), tc)
		T.eq(U.FindToolCupboardPiece({ piece("wall", "wood") }), nil)
		T.deepEq(U.ComputeTcStorageTotals(tc), { wood = 35 })
		T.deepEq(U.ComputeTcStorageTotals(nil), {})
	end)

	T.test("protected hours = min(stored / hourly) over resources", function()
		local tc = piece("tool_cupboard", "wood", {
			Storage = { ["1"] = { Id = "wood", Count = 100 }, ["2"] = { Id = "stone", Count = 30 } },
		})
		local hours, missing = U.ComputeProtectedHours(tc, { wood = 10, stone = 10 })
		T.near(hours, 3)
		T.deepEq(missing, {})
		local zero, missing2 = U.ComputeProtectedHours(tc, { wood = 10, metal_fragments = 1 })
		T.eq(zero, 0)
		T.eq(missing2.metal_fragments, true)
		T.eq((U.ComputeProtectedHours(tc, {})), 24, "no upkeep -> 24h")
		T.eq((U.ComputeProtectedHours(nil, { wood = 1 })), 0, "no TC -> 0h")
	end)

	T.test("base tier thresholds", function()
		T.eq(U.ComputeBaseTier({ piece("foundation", "armored") }, false), 0, "no active TC")
		local function make(n: number, tier: string)
			local list = {}
			for i = 1, n do
				list[i] = piece("foundation", tier, { Uid = tostring(i) })
			end
			return list
		end
		T.eq(U.ComputeBaseTier(make(prog.Tier1.MinStructuralPieces - 1, "wood"), true), 0)
		T.eq(U.ComputeBaseTier(make(prog.Tier1.MinStructuralPieces, "wood"), true), 1)
		local n3 = math.max(prog.Tier3.MinStructuralPieces, prog.Tier3.MinQualifiedPieces)
		T.eq(U.ComputeBaseTier(make(n3, "armored"), true), 3)
		-- deployables do not count as structure
		local deploys = {}
		for i = 1, prog.Tier1.MinStructuralPieces do
			deploys[i] = piece("storage_box", "wood", { Uid = tostring(i) })
		end
		T.eq(U.ComputeBaseTier(deploys, true), 0)
	end)

	T.test("TC storage affordability and consumption", function()
		local tc = piece("tool_cupboard", "wood", {
			Storage = {
				["1"] = { Id = "wood", Count = 30 },
				["2"] = { Id = "wood", Count = 20 },
				["3"] = { Id = "stone", Count = 5 },
			},
		})
		T.truthy(U.CanAffordInTcStorage(tc, { wood = 50, stone = 5 }))
		T.falsy(U.CanAffordInTcStorage(tc, { wood = 51 }))
		T.falsy(U.CanAffordInTcStorage(nil, { wood = 1 }))
		T.truthy(U.ConsumeCostFromTcStorage(tc, { wood = 40, stone = 5 }))
		T.deepEq(U.ComputeTcStorageTotals(tc), { wood = 10 })
		T.falsy(U.ConsumeCostFromTcStorage(tc, { wood = 11 }))
		T.deepEq(U.ComputeTcStorageTotals(tc), { wood = 10 }, "failed consume changes nothing")
	end)

	T.test("depositing resources into TC storage", function()
		local tc = piece("tool_cupboard", "wood", { Storage = {} })
		local added = U.DepositResourceToTcStorage(tc, "wood", 25.7)
		T.eq(added, 25)
		T.eq(U.ComputeTcStorageTotals(tc).wood, 25)
		T.eq(U.DepositResourceToTcStorage(tc, "wood", 0), 0)
	end)
end
