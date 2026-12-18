--!nocheck
-- BuildingGeometry: piece normalisation, yaw maths, legacy grid conversion, sockets, HP.
local roblox = require("@lune/roblox")
local CFrame = roblox.CFrame

return function(T)
	local G = T.h:require("ReplicatedStorage.Shared.BuildingGeometry")
	local Common = T.h:require("ReplicatedStorage.Shared.BuildingGeometry.Common")
	local BuildingConfig = T.h:require("ReplicatedStorage.Shared.configs.BuildingConfig")

	T.test("canonical piece types", function()
		T.eq(G.CanonicalPieceType("TriangleFoundation"), "triangle_foundation")
		T.eq(G.CanonicalPieceType("floor"), "roof")
		T.eq(G.CanonicalPieceType("wall"), "wall")
	end)

	T.test("yaw quantisation to 30 degrees", function()
		T.eq(G.QuantizeYaw30(0), 0)
		T.eq(G.QuantizeYaw30(14), 0)
		T.eq(G.QuantizeYaw30(16), 30)
		T.eq(G.QuantizeYaw30(350), 0)
		T.eq(G.QuantizeYaw30(-30), 330)
	end)

	T.test("ExtractYawDegrees inverts ComposeWorldCFrame", function()
		for _, deg in { 0, 30, 90, 150, 210, 300 } do
			local cf = G.ComposeWorldCFrame(1, 2, 3, deg)
			T.near(G.ExtractYawDegrees(cf), deg, 1e-3, tostring(deg))
		end
	end)

	T.test("legacy grid pieces convert to world positions", function()
		local f = G.ConvertLegacyGridPiece("foundation", 1, 0, 2, 0)
		T.near(f.Position.X, Common.GRID_SIZE * 1, 1e-6)
		T.near(f.Position.Z, Common.GRID_SIZE * 2, 1e-6)
		local w = G.ConvertLegacyGridPiece("wall", 0, 0, 0, 0)
		T.near(w.Position.Y, Common.FOUNDATION_THICKNESS, 1e-6)
		T.near(w.Position.Z, -Common.GRID_SIZE * 0.5, 1e-6)
		local r = G.ConvertLegacyGridPiece("roof", 0, 1, 0, 0)
		T.near(r.Position.Y, Common.WALL_HEIGHT + Common.FOUNDATION_THICKNESS + Common.WALL_BODY_HEIGHT, 1e-6)
	end)

	T.test("GetPieceWorldCFrame prefers Pos over Grid", function()
		local cf = G.GetPieceWorldCFrame({ PieceType = "foundation", PosX = 5, PosY = 1, PosZ = -2, RotY = 90 })
		T.near(cf.Position.X, 5)
		T.near(G.ExtractYawDegrees(cf), 90, 1e-3)
		local legacy = G.GetPieceWorldCFrame({ PieceType = "foundation", GridX = 1, GridY = 0, GridZ = 0, RotY = 0 })
		T.near(legacy.Position.X, Common.GRID_SIZE)
	end)

	T.test("socket sets per piece type", function()
		T.eq(#G.GetPieceSockets("foundation"), 6)
		T.eq(#G.GetPieceSockets("quarter_wall"), 0)
		T.eq(#G.GetPieceSockets("no_such_piece"), 0)
		T.truthy(#G.GetPieceSockets("triangle_foundation") > 0)
		T.truthy(#G.GetPieceSockets("wall") > 0)
		for _, socket in G.GetPieceSockets("foundation") do
			T.eq(G.GetSocketById("foundation", socket.Id), socket)
		end
	end)

	T.test("socket compatibility rules", function()
		local edge, top, center
		for _, socket in G.GetPieceSockets("foundation") do
			if socket.Kind == "Edge" and edge == nil then
				edge = socket
			elseif socket.Kind == "Top" then
				top = socket
			elseif socket.Kind == "Center" then
				center = socket
			end
		end
		T.truthy(edge, "foundation has an Edge socket")
		T.truthy(G.IsSocketCompatible("foundation", edge, "wall"))
		T.truthy(G.IsSocketCompatible("foundation", edge, "foundation"))
		T.falsy(G.IsSocketCompatible("foundation", edge, "roof"))
		if top ~= nil then
			T.truthy(G.IsSocketCompatible("foundation", top, "roof"))
			T.falsy(G.IsSocketCompatible("foundation", top, "triangle_floor"))
		end
		if center ~= nil then
			T.truthy(G.IsSocketCompatible("foundation", center, "square_stairs"))
			T.falsy(G.IsSocketCompatible("foundation", center, "triangle_stairs"))
			T.falsy(G.IsSocketCompatible("foundation", center, "auto_turret"), "defense is not a Center deployable")
		end
		T.eq(G.GetSocketSlotKey(edge, "wall", nil), edge.Id .. ":Wall")
		T.eq(G.GetSocketSlotKey(edge, "foundation", nil), edge.Id .. ":Surface")
	end)

	T.test("max HP = BaseHp * tier multiplier", function()
		for _, pieceType in { "foundation", "wall", "roof" } do
			for _, tier in BuildingConfig.TierOrder do
				local expected =
					math.floor(BuildingConfig.Pieces[pieceType].BaseHp * BuildingConfig.Tiers[tier].HpMultiplier + 0.5)
				T.eq(G.ComputeMaxHp(pieceType, tier), expected, pieceType .. "/" .. tier)
			end
		end
		T.eq(G.ComputeMaxHp("no_such_piece", "wood"), 100)
	end)

	T.test("CreateModel builds every piece type with a PrimaryPart", function()
		for _, pieceType in BuildingConfig.PieceOrder do
			local model = G.CreateModel(pieceType, CFrame.new(0, 0, 0), false)
			T.truthy(model, pieceType)
			T.truthy(model.PrimaryPart, pieceType .. " PrimaryPart")
		end
	end)
end
