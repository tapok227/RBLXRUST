--!strict
-- Подмодуль BuildingGeometry (публичный API — через Shared.BuildingGeometry).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Common = require(script.Parent.Common)

type BuildPieceType = Types.BuildPieceType
type DefenseMountSurface = Types.DefenseMountSurface

local spawnPrim = Common.spawnPrim

local DeployableModels = {}

-- Ветки бывшего BuildingGeometry.CreateModel; nil, если тип не из этой группы.
function DeployableModels.Build(
	canonical: BuildPieceType,
	model: Model,
	worldCF: CFrame,
	isGhost: boolean,
	_mountSurface: DefenseMountSurface?
): (BasePart?, CFrame)
	local primaryPart: BasePart? = nil
	local primaryLocalCF = CFrame.identity

	if canonical == "storage_box" then
		primaryLocalCF = CFrame.new(0, 1.2, 0)
		primaryPart =
			spawnPrim("Part", model, "ChestBody", Vector3.new(4.0, 2.4, 2.5), worldCF * primaryLocalCF, isGhost)
		spawnPrim("Part", model, "ChestLid", Vector3.new(4.2, 0.4, 2.7), worldCF * CFrame.new(0, 2.6, 0), isGhost)
	elseif canonical == "tool_cupboard" then
		primaryLocalCF = CFrame.new(0, 2.7, 0)
		primaryPart =
			spawnPrim("Part", model, "CabinetBody", Vector3.new(3.2, 5.4, 2.2), worldCF * primaryLocalCF, isGhost)
		spawnPrim(
			"Part",
			model,
			"CabinetDoor",
			Vector3.new(2.8, 4.8, 0.2),
			worldCF * CFrame.new(0, 2.6, -1.15),
			isGhost
		)
		spawnPrim("Part", model, "TopTrim", Vector3.new(3.5, 0.35, 2.5), worldCF * CFrame.new(0, 5.55, 0), isGhost)
		spawnPrim(
			"Part",
			model,
			"LockPlate",
			Vector3.new(0.5, 0.7, 0.25),
			worldCF * CFrame.new(1.0, 2.7, -1.25),
			isGhost
		)
	elseif canonical == "workbench_1" then
		primaryLocalCF = CFrame.new(0, 2.3, 0)
		primaryPart =
			spawnPrim("Part", model, "TableTop", Vector3.new(5.0, 0.6, 3.0), worldCF * primaryLocalCF, isGhost)
		spawnPrim("Part", model, "LeftLeg", Vector3.new(0.6, 2.0, 2.6), worldCF * CFrame.new(-2.0, 1.0, 0), isGhost)
		spawnPrim("Part", model, "RightLeg", Vector3.new(0.6, 2.0, 2.6), worldCF * CFrame.new(2.0, 1.0, 0), isGhost)
		if not isGhost then
			model:SetAttribute("StationType", "workbench_1")
		end
	elseif canonical == "workbench_2" then
		primaryLocalCF = CFrame.new(0, 2.4, 0)
		primaryPart =
			spawnPrim("Part", model, "TableTop", Vector3.new(5.4, 0.6, 3.2), worldCF * primaryLocalCF, isGhost)
		spawnPrim("Part", model, "LeftLeg", Vector3.new(0.7, 2.1, 2.8), worldCF * CFrame.new(-2.2, 1.05, 0), isGhost)
		spawnPrim("Part", model, "RightLeg", Vector3.new(0.7, 2.1, 2.8), worldCF * CFrame.new(2.2, 1.05, 0), isGhost)
		spawnPrim("Part", model, "BackPanel", Vector3.new(5.2, 2.2, 0.3), worldCF * CFrame.new(0, 3.8, 1.4), isGhost)
		spawnPrim("Part", model, "ToolRack", Vector3.new(4.6, 0.4, 0.5), worldCF * CFrame.new(0, 4.7, 1.15), isGhost)
		if not isGhost then
			model:SetAttribute("StationType", "workbench_2")
		end
	elseif canonical == "workbench_3" then
		primaryLocalCF = CFrame.new(0, 2.5, 0)
		primaryPart =
			spawnPrim("Part", model, "TableTop", Vector3.new(5.8, 0.7, 3.4), worldCF * primaryLocalCF, isGhost)
		spawnPrim("Part", model, "LeftLeg", Vector3.new(0.8, 2.2, 3.0), worldCF * CFrame.new(-2.35, 1.1, 0), isGhost)
		spawnPrim("Part", model, "RightLeg", Vector3.new(0.8, 2.2, 3.0), worldCF * CFrame.new(2.35, 1.1, 0), isGhost)
		spawnPrim("Part", model, "BackPanel", Vector3.new(5.6, 2.6, 0.35), worldCF * CFrame.new(0, 4.15, 1.45), isGhost)
		spawnPrim("Part", model, "TopLamp", Vector3.new(4.8, 0.35, 0.6), worldCF * CFrame.new(0, 5.55, 1.1), isGhost)
		if not isGhost then
			model:SetAttribute("StationType", "workbench_3")
		end
	elseif canonical == "research_table" then
		primaryLocalCF = CFrame.new(0, 2.35, 0)
		primaryPart =
			spawnPrim("Part", model, "TableTop", Vector3.new(4.8, 0.5, 2.9), worldCF * primaryLocalCF, isGhost)
		spawnPrim("Part", model, "LeftLeg", Vector3.new(0.55, 2.1, 2.5), worldCF * CFrame.new(-1.95, 1.05, 0), isGhost)
		spawnPrim("Part", model, "RightLeg", Vector3.new(0.55, 2.1, 2.5), worldCF * CFrame.new(1.95, 1.05, 0), isGhost)
		spawnPrim(
			"Part",
			model,
			"BlueprintPad",
			Vector3.new(2.4, 0.08, 1.7),
			worldCF * CFrame.new(-0.3, 2.64, 0),
			isGhost
		)
		spawnPrim(
			"Part",
			model,
			"LampPost",
			Vector3.new(0.22, 1.4, 0.22),
			worldCF * CFrame.new(1.65, 3.3, 0.9),
			isGhost
		)
		spawnPrim(
			"Part",
			model,
			"LampHead",
			Vector3.new(0.75, 0.35, 0.55),
			worldCF * CFrame.new(1.45, 4.0, 0.75),
			isGhost
		)
		if not isGhost then
			model:SetAttribute("StationType", "research_table")
			model:SetAttribute("IsResearchTable", true)
		end
	elseif canonical == "assault_ladder" then
		primaryLocalCF = CFrame.new(-1.1, 5.0, 0)
		primaryPart =
			spawnPrim("Part", model, "LeftRail", Vector3.new(0.28, 10.0, 0.35), worldCF * primaryLocalCF, isGhost)
		spawnPrim("Part", model, "RightRail", Vector3.new(0.28, 10.0, 0.35), worldCF * CFrame.new(1.1, 5.0, 0), isGhost)
		for rungIdx = 1, 7 do
			local rungY = rungIdx * 1.25
			spawnPrim(
				"Part",
				model,
				string.format("Rung_%d", rungIdx),
				Vector3.new(2.0, 0.25, 0.3),
				worldCF * CFrame.new(0, rungY, 0),
				isGhost
			)
		end
	elseif canonical == "barricade" then
		primaryLocalCF = CFrame.new(0, 2.1, 0)
		primaryPart =
			spawnPrim("Part", model, "MainWall", Vector3.new(8.0, 4.2, 1.4), worldCF * primaryLocalCF, isGhost)
		spawnPrim("Part", model, "TopCap", Vector3.new(8.2, 0.4, 1.6), worldCF * CFrame.new(0, 4.3, 0), isGhost)
		spawnPrim(
			"WedgePart",
			model,
			"BraceLeft",
			Vector3.new(0.7, 3.2, 1.8),
			worldCF * CFrame.new(-2.8, 1.6, -1.5) * CFrame.Angles(0, math.rad(180), 0),
			isGhost
		)
		spawnPrim(
			"WedgePart",
			model,
			"BraceRight",
			Vector3.new(0.7, 3.2, 1.8),
			worldCF * CFrame.new(2.8, 1.6, -1.5) * CFrame.Angles(0, math.rad(180), 0),
			isGhost
		)
	elseif canonical == "floor_spikes" then
		primaryLocalCF = CFrame.new(0, 0.125, 0)
		primaryPart =
			spawnPrim("Part", model, "BasePlate", Vector3.new(4.6, 0.25, 4.6), worldCF * primaryLocalCF, isGhost)
		local offsets = { -1.4, 0, 1.4 }
		local spikeIndex = 0
		for _, ox in offsets do
			for _, oz in offsets do
				spikeIndex += 1
				local spike = spawnPrim(
					"WedgePart",
					model,
					string.format("Spike_%d", spikeIndex),
					Vector3.new(0.45, 1.35, 0.45),
					worldCF * CFrame.new(ox, 0.925, oz) * CFrame.Angles(0, math.rad((spikeIndex % 4) * 90), 0),
					isGhost
				)
				spike.CanCollide = false
			end
		end
	elseif canonical == "landmine" then
		primaryLocalCF = CFrame.new(0, 0.175, 0)
		primaryPart =
			spawnPrim("Part", model, "MineBody", Vector3.new(2.2, 0.35, 2.2), worldCF * primaryLocalCF, isGhost)
		spawnPrim(
			"Part",
			model,
			"MineRim",
			Vector3.new(1.8, 0.2, 1.8),
			worldCF * CFrame.new(0, 0.35, 0) * CFrame.Angles(0, math.rad(45), 0),
			isGhost
		)
		local plate = spawnPrim(
			"Part",
			model,
			"PressurePlate",
			Vector3.new(1.15, 0.15, 1.15),
			worldCF * CFrame.new(0, 0.48, 0),
			isGhost
		)
		plate.CanCollide = false
		local indicator = spawnPrim(
			"Part",
			model,
			"IndicatorLight",
			Vector3.new(0.28, 0.14, 0.28),
			worldCF * CFrame.new(0, 0.56, -0.35),
			isGhost
		)
		indicator.CanCollide = false
	end
	return primaryPart, primaryLocalCF
end

return DeployableModels
