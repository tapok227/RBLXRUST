--!strict
-- Подмодуль BuildingGeometry (публичный API — через Shared.BuildingGeometry).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Common = require(script.Parent.Common)

type BuildPieceType = Types.BuildPieceType
type DefenseMountSurface = Types.DefenseMountSurface

local spawnPrim = Common.spawnPrim

local DefenseModels = {}

-- Ветки бывшего BuildingGeometry.CreateModel; nil, если тип не из этой группы.
function DefenseModels.Build(
	canonical: BuildPieceType,
	model: Model,
	worldCF: CFrame,
	isGhost: boolean,
	mountSurface: DefenseMountSurface?
): (BasePart?, CFrame)
	local primaryPart: BasePart? = nil
	local primaryLocalCF = CFrame.identity

	if canonical == "shotgun_trap" then
		local resolvedMount: DefenseMountSurface = if mountSurface == "Ceiling" then "Ceiling" else "Wall"
		if resolvedMount == "Ceiling" then
			primaryLocalCF = CFrame.new(0, -0.125, 0)
			primaryPart =
				spawnPrim("Part", model, "MountBracket", Vector3.new(1.6, 0.25, 1.8), worldCF * primaryLocalCF, isGhost)
			spawnPrim(
				"Part",
				model,
				"SupportStem",
				Vector3.new(0.5, 0.65, 0.7),
				worldCF * CFrame.new(0, -0.55, 0),
				isGhost
			)
			local pitchCF = CFrame.new(0, -0.95, 0) * CFrame.Angles(math.rad(-15), 0, 0)
			spawnPrim("Part", model, "TrapHousing", Vector3.new(1.2, 0.75, 1.9), worldCF * pitchCF, isGhost)
			spawnPrim(
				"Part",
				model,
				"BarrelLeft",
				Vector3.new(0.22, 0.22, 1.4),
				worldCF * pitchCF * CFrame.new(-0.22, 0.08, -1.2),
				isGhost
			)
			spawnPrim(
				"Part",
				model,
				"BarrelRight",
				Vector3.new(0.22, 0.22, 1.4),
				worldCF * pitchCF * CFrame.new(0.22, 0.08, -1.2),
				isGhost
			)
			local muzzle = spawnPrim(
				"Part",
				model,
				"Muzzle",
				Vector3.new(0.45, 0.25, 0.2),
				worldCF * pitchCF * CFrame.new(0, 0.08, -1.9),
				isGhost
			)
			muzzle.CanCollide = false
			local indicator = spawnPrim(
				"Part",
				model,
				"IndicatorLight",
				Vector3.new(0.25, 0.2, 0.25),
				worldCF * pitchCF * CFrame.new(0, 0.42, -0.4),
				isGhost
			)
			indicator.CanCollide = false
		else
			primaryLocalCF = CFrame.new(0, 0, -0.125)
			primaryPart =
				spawnPrim("Part", model, "MountBracket", Vector3.new(1.8, 1.4, 0.25), worldCF * primaryLocalCF, isGhost)
			spawnPrim(
				"Part",
				model,
				"TrapHousing",
				Vector3.new(1.2, 0.75, 1.9),
				worldCF * CFrame.new(0, 0, -1.1),
				isGhost
			)
			spawnPrim(
				"Part",
				model,
				"BarrelLeft",
				Vector3.new(0.22, 0.22, 1.4),
				worldCF * CFrame.new(-0.22, 0.08, -2.3),
				isGhost
			)
			spawnPrim(
				"Part",
				model,
				"BarrelRight",
				Vector3.new(0.22, 0.22, 1.4),
				worldCF * CFrame.new(0.22, 0.08, -2.3),
				isGhost
			)
			local muzzle = spawnPrim(
				"Part",
				model,
				"Muzzle",
				Vector3.new(0.45, 0.25, 0.2),
				worldCF * CFrame.new(0, 0.08, -3.0),
				isGhost
			)
			muzzle.CanCollide = false
			local indicator = spawnPrim(
				"Part",
				model,
				"IndicatorLight",
				Vector3.new(0.25, 0.2, 0.25),
				worldCF * CFrame.new(0, 0.42, -1.5),
				isGhost
			)
			indicator.CanCollide = false
		end
	elseif canonical == "auto_turret" then
		primaryLocalCF = CFrame.new(0, 0.225, 0)
		primaryPart =
			spawnPrim("Part", model, "BasePedestal", Vector3.new(2.0, 0.45, 2.0), worldCF * primaryLocalCF, isGhost)
		spawnPrim("Part", model, "PivotPost", Vector3.new(0.75, 1.85, 0.75), worldCF * CFrame.new(0, 1.35, 0), isGhost)
		for legIdx = 1, 3 do
			local angle = math.rad((legIdx - 1) * 120)
			local legBase = (CFrame.Angles(0, angle, 0) * CFrame.new(0, 0.3, -1.05)).Position
			local legTop = Vector3.new(0, 1.85, 0)
			local mid = (legBase + legTop) * 0.5
			local legLen = (legTop - legBase).Magnitude
			local legCF = CFrame.lookAt(mid, legTop) * CFrame.Angles(math.rad(90), 0, 0)
			spawnPrim(
				"Part",
				model,
				string.format("Leg_%d", legIdx),
				Vector3.new(0.28, legLen, 0.3),
				worldCF * legCF,
				isGhost
			)
		end
		spawnPrim("Part", model, "TurretHead", Vector3.new(1.45, 0.9, 2.0), worldCF * CFrame.new(0, 2.55, 0), isGhost)
		spawnPrim(
			"Part",
			model,
			"AmmoDrum",
			Vector3.new(0.75, 0.85, 0.75),
			worldCF * CFrame.new(0.9, 2.45, 0.2),
			isGhost
		)
		spawnPrim(
			"Part",
			model,
			"TurretBarrel",
			Vector3.new(0.28, 0.28, 1.8),
			worldCF * CFrame.new(0, 2.55, -1.65),
			isGhost
		)
		local muzzle = spawnPrim(
			"Part",
			model,
			"Muzzle",
			Vector3.new(0.35, 0.35, 0.2),
			worldCF * CFrame.new(0, 2.55, -2.55),
			isGhost
		)
		muzzle.CanCollide = false
		local sensor = spawnPrim(
			"Part",
			model,
			"SensorLight",
			Vector3.new(0.35, 0.25, 0.25),
			worldCF * CFrame.new(0, 3.05, -0.65),
			isGhost
		)
		sensor.CanCollide = false
	elseif canonical == "hbhf_sensor" then
		local resolvedMount: DefenseMountSurface = if mountSurface == "Ceiling" then "Ceiling" else "Wall"
		if resolvedMount == "Ceiling" then
			primaryLocalCF = CFrame.new(0, -0.1, 0)
			primaryPart =
				spawnPrim("Part", model, "MountPlate", Vector3.new(1.3, 0.2, 1.3), worldCF * primaryLocalCF, isGhost)
			spawnPrim(
				"Part",
				model,
				"SensorBody",
				Vector3.new(1.0, 0.55, 1.0),
				worldCF * CFrame.new(0, -0.48, 0),
				isGhost
			)
			spawnPrim(
				"Part",
				model,
				"LensHousing",
				Vector3.new(0.75, 0.2, 0.75),
				worldCF * CFrame.new(0, -0.82, 0),
				isGhost
			)
			local indicator = spawnPrim(
				"Part",
				model,
				"SensorLight",
				Vector3.new(0.32, 0.16, 0.32),
				worldCF * CFrame.new(0, -0.94, 0),
				isGhost
			)
			indicator.CanCollide = false
			local antenna = spawnPrim(
				"Part",
				model,
				"Antenna",
				Vector3.new(0.1, 0.65, 0.1),
				worldCF * CFrame.new(0.38, -0.55, 0.38),
				isGhost
			)
			antenna.CanCollide = false
		else
			primaryLocalCF = CFrame.new(0, 0, -0.1)
			primaryPart =
				spawnPrim("Part", model, "MountPlate", Vector3.new(1.3, 1.3, 0.2), worldCF * primaryLocalCF, isGhost)
			spawnPrim(
				"Part",
				model,
				"SensorBody",
				Vector3.new(1.0, 1.0, 0.55),
				worldCF * CFrame.new(0, 0, -0.48),
				isGhost
			)
			spawnPrim(
				"Part",
				model,
				"LensHousing",
				Vector3.new(0.75, 0.75, 0.2),
				worldCF * CFrame.new(0, 0, -0.82),
				isGhost
			)
			local indicator = spawnPrim(
				"Part",
				model,
				"SensorLight",
				Vector3.new(0.32, 0.32, 0.16),
				worldCF * CFrame.new(0, 0, -0.94),
				isGhost
			)
			indicator.CanCollide = false
			local antenna = spawnPrim(
				"Part",
				model,
				"Antenna",
				Vector3.new(0.1, 0.75, 0.1),
				worldCF * CFrame.new(0.38, 0.75, -0.45),
				isGhost
			)
			antenna.CanCollide = false
		end
	elseif canonical == "smart_door" then
		primaryLocalCF = CFrame.new(0, 0.1, 0)
		primaryPart =
			spawnPrim("Part", model, "DoorThreshold", Vector3.new(4.9, 0.2, 0.6), worldCF * primaryLocalCF, isGhost)
		spawnPrim(
			"Part",
			model,
			"DoorFrameLeft",
			Vector3.new(0.25, 7.55, 0.6),
			worldCF * CFrame.new(-2.375, 3.775, 0),
			isGhost
		)
		spawnPrim(
			"Part",
			model,
			"DoorFrameRight",
			Vector3.new(0.25, 7.55, 0.6),
			worldCF * CFrame.new(2.375, 3.775, 0),
			isGhost
		)
		spawnPrim("Part", model, "DoorFrameTop", Vector3.new(5.0, 0.35, 0.6), worldCF * CFrame.new(0, 7.45, 0), isGhost)
		spawnPrim("Part", model, "ServoBox", Vector3.new(1.15, 0.48, 0.75), worldCF * CFrame.new(0, 7.35, 0), isGhost)
		local doorIndicator = spawnPrim(
			"Part",
			model,
			"DoorIndicator",
			Vector3.new(0.35, 0.25, 0.85),
			worldCF * CFrame.new(1.65, 7.35, 0),
			isGhost
		)
		doorIndicator.CanCollide = false

		local closedCF = worldCF * CFrame.new(0, 3.75, 0)
		local hingeCF = worldCF * CFrame.new(-2.25, 3.75, 0)
		local openCF = hingeCF * CFrame.Angles(0, math.rad(95), 0) * CFrame.new(2.25, 0, 0)
		local doorPanel = spawnPrim("Part", model, "DoorPanel", Vector3.new(4.5, 7.25, 0.35), closedCF, isGhost)
		if not isGhost then
			doorPanel:SetAttribute("ClosedCFrame", closedCF)
			doorPanel:SetAttribute("OpenCFrame", openCF)
			model:SetAttribute("IsSmartDoor", true)
			model:SetAttribute("HasDoor", true)
			model:SetAttribute("DoorOpen", false)
		end
	end
	return primaryPart, primaryLocalCF
end

return DefenseModels
