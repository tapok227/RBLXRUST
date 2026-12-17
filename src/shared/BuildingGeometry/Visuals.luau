--!strict
-- Подмодуль BuildingGeometry (публичный API — через Shared.BuildingGeometry).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Common = require(script.Parent.Common)

type BuildPieceType = Types.BuildPieceType
type BuildTier = Types.BuildTier

local Visuals = {}

function Visuals.ApplyTierVisuals(model: Model, pieceType: BuildPieceType, tier: BuildTier)
	local canonical = Common.CanonicalPieceType(pieceType)
	local tierCfg = BuildingConfig.Tiers[tier] or BuildingConfig.Tiers.wood
	for _, child in model:GetDescendants() do
		if child:IsA("BasePart") then
			if canonical == "storage_box" then
				child.Material = Enum.Material.Wood
				child.Color = if child.Name == "ChestLid"
					then Color3.fromRGB(95, 62, 32)
					else Color3.fromRGB(130, 88, 48)
			elseif canonical == "tool_cupboard" then
				if child.Name == "LockPlate" then
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(205, 165, 70)
				elseif child.Name == "CabinetDoor" or child.Name == "TopTrim" then
					child.Material = Enum.Material.WoodPlanks
					child.Color = Color3.fromRGB(115, 78, 44)
				else
					child.Material = Enum.Material.WoodPlanks
					child.Color = Color3.fromRGB(148, 102, 58)
				end
			elseif canonical == "workbench_1" then
				child.Material = if child.Name == "TableTop" then Enum.Material.WoodPlanks else Enum.Material.Metal
				child.Color = if child.Name == "TableTop"
					then Color3.fromRGB(150, 105, 65)
					else Color3.fromRGB(70, 74, 80)
			elseif canonical == "workbench_2" then
				if child.Name == "ToolRack" then
					child.Material = Enum.Material.WoodPlanks
					child.Color = Color3.fromRGB(165, 118, 72)
				else
					child.Material = Enum.Material.Metal
					child.Color = if child.Name == "TableTop"
						then Color3.fromRGB(96, 112, 130)
						else Color3.fromRGB(62, 70, 80)
				end
			elseif canonical == "workbench_3" then
				if child.Name == "TopLamp" then
					child.Material = Enum.Material.Neon
					child.Color = Color3.fromRGB(80, 215, 255)
				else
					child.Material = Enum.Material.DiamondPlate
					child.Color = if child.Name == "TableTop"
						then Color3.fromRGB(68, 78, 92)
						else Color3.fromRGB(45, 52, 62)
				end
			elseif canonical == "research_table" then
				if child.Name == "BlueprintPad" then
					child.Material = Enum.Material.SmoothPlastic
					child.Color = Color3.fromRGB(44, 118, 210)
				elseif child.Name == "LampHead" then
					child.Material = Enum.Material.Neon
					child.Color = Color3.fromRGB(255, 224, 130)
				elseif child.Name == "TableTop" then
					child.Material = Enum.Material.WoodPlanks
					child.Color = Color3.fromRGB(132, 92, 54)
				else
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(65, 72, 82)
				end
			elseif canonical == "assault_ladder" then
				child.Material = Enum.Material.WoodPlanks
				child.Color = if string.sub(child.Name, 1, 4) == "Rung"
					then Color3.fromRGB(185, 136, 84)
					else Color3.fromRGB(132, 92, 54)
			elseif canonical == "barricade" then
				if child.Name == "MainWall" or child.Name == "TopCap" then
					child.Material = Enum.Material.WoodPlanks
					child.Color = Color3.fromRGB(145, 108, 68)
				else
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(86, 94, 102)
				end
			elseif canonical == "floor_spikes" then
				if child.Name == "BasePlate" then
					child.Material = Enum.Material.WoodPlanks
					child.Color = Color3.fromRGB(132, 92, 54)
				else
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(150, 158, 168)
				end
			elseif canonical == "landmine" then
				if child.Name == "IndicatorLight" then
					child.Material = Enum.Material.Neon
					child.Color = Color3.fromRGB(255, 55, 55)
				elseif child.Name == "PressurePlate" then
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(98, 106, 88)
				else
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(64, 72, 58)
				end
			elseif canonical == "shotgun_trap" then
				if child.Name == "IndicatorLight" then
					child.Material = Enum.Material.Neon
					child.Color = Color3.fromRGB(255, 75, 55)
				elseif child.Name == "MountBracket" then
					child.Material = Enum.Material.WoodPlanks
					child.Color = Color3.fromRGB(122, 84, 48)
				else
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(62, 68, 76)
				end
			elseif canonical == "auto_turret" then
				if child.Name == "SensorLight" then
					child.Material = Enum.Material.Neon
					child.Color = Color3.fromRGB(65, 225, 110)
				elseif child.Name == "TurretBarrel" or child.Name == "Muzzle" then
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(40, 44, 50)
				elseif child.Name == "TurretHead" or child.Name == "AmmoDrum" then
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(76, 84, 94)
				else
					child.Material = Enum.Material.DiamondPlate
					child.Color = Color3.fromRGB(88, 92, 96)
				end
			elseif canonical == "hbhf_sensor" then
				if child.Name == "SensorLight" then
					child.Material = Enum.Material.Neon
					child.Color = Color3.fromRGB(65, 225, 110)
				elseif child.Name == "LensHousing" then
					child.Material = Enum.Material.SmoothPlastic
					child.Color = Color3.fromRGB(32, 38, 46)
				elseif child.Name == "Antenna" then
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(165, 172, 182)
				else
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(76, 86, 98)
				end
			elseif canonical == "smart_door" then
				if child.Name == "DoorIndicator" then
					child.Material = Enum.Material.Neon
					child.Color = Color3.fromRGB(220, 65, 65)
				elseif child.Name == "ServoBox" then
					child.Material = Enum.Material.DiamondPlate
					child.Color = Color3.fromRGB(52, 60, 72)
				elseif child.Name == "DoorPanel" then
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(92, 102, 114)
				else
					child.Material = Enum.Material.Metal
					child.Color = Color3.fromRGB(62, 70, 80)
				end
			elseif child.Name == "DoorPanel" then
				child.Material = tierCfg.Material
				child.Color = tierCfg.Color:Lerp(Color3.new(0, 0, 0), 0.18)
			else
				child.Material = tierCfg.Material
				child.Color = tierCfg.Color
			end
		end
	end
end

local PRESERVED_INDICATOR_NAMES: { [string]: boolean } = {
	SensorLight = true,
	IndicatorLight = true,
	DoorIndicator = true,
	TopLamp = true,
	LampHead = true,
}

function Visuals.ApplyWearVisuals(model: Model, pieceType: BuildPieceType, tier: BuildTier, hp: number, maxHp: number)
	local canonical = Common.CanonicalPieceType(pieceType)
	local ratio = if maxHp > 0 then math.clamp(hp / maxHp, 0, 1) else 1

	local savedIndicatorColors: { [string]: Color3 } = {}
	for _, desc in model:GetDescendants() do
		if
			(desc.Name == "WearSmoke" and desc:IsA("Smoke"))
			or (string.sub(desc.Name, 1, 10) == "WearCrack_" and desc:IsA("BasePart"))
		then
			desc:Destroy()
		elseif desc:IsA("BasePart") and PRESERVED_INDICATOR_NAMES[desc.Name] then
			savedIndicatorColors[desc.Name] = desc.Color
		end
	end

	Visuals.ApplyTierVisuals(model, canonical, tier)
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") and savedIndicatorColors[desc.Name] ~= nil then
			desc.Color = savedIndicatorColors[desc.Name]
		end
	end

	if ratio >= 0.6 then
		model:SetAttribute("WearState", "Healthy")
		return
	end

	local isSevere = ratio < 0.3
	local darkenTarget = if isSevere then Color3.fromRGB(16, 14, 14) else Color3.fromRGB(28, 26, 24)
	local darkenAlpha = if isSevere then 0.52 else 0.28
	model:SetAttribute("WearState", if isSevere then "Critical" else "Damaged")

	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") and not PRESERVED_INDICATOR_NAMES[desc.Name] then
			desc.Color = desc.Color:Lerp(darkenTarget, darkenAlpha)
			if
				desc.Material == Enum.Material.Metal
				or desc.Material == Enum.Material.DiamondPlate
				or desc.Material == Enum.Material.CorrodedMetal
			then
				desc.Material = Enum.Material.CorrodedMetal
			else
				desc.Material = Enum.Material.Concrete
			end
		end
	end

	if isSevere then
		local primary = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
		if primary ~= nil then
			local smoke = Instance.new("Smoke")
			smoke.Name = "WearSmoke"
			smoke.Color = Color3.fromRGB(58, 56, 54)
			smoke.Opacity = 0.22
			smoke.RiseVelocity = 2.5
			smoke.Size = 2.2
			smoke.Parent = primary

			local sz = primary.Size
			local crackLen = math.clamp(math.min(sz.X, sz.Y) * 0.55, 0.7, 3.6)
			if canonical == "sloped_roof" then
				local slopeAngle = math.atan2(sz.Y, sz.Z)
				local slopeBase = CFrame.Angles(-slopeAngle, 0, 0)
				local slopeOffsets = {
					slopeBase * CFrame.new(-sz.X * 0.22, 0.05, -1.6) * CFrame.Angles(0, math.rad(28), 0),
					slopeBase * CFrame.new(sz.X * 0.18, 0.05, 1.4) * CFrame.Angles(0, math.rad(-34), 0),
					slopeBase * CFrame.new(0, 0.05, 0) * CFrame.Angles(0, math.rad(55), 0),
				}
				for idx, relCF in slopeOffsets do
					local crack = Instance.new("Part")
					crack.Name = string.format("WearCrack_%d", idx)
					crack.Anchored = true
					crack.CanCollide = false
					crack.CanQuery = false
					crack.CanTouch = false
					crack.CastShadow = false
					crack.Material = Enum.Material.Slate
					crack.Color = Color3.fromRGB(14, 12, 12)
					crack.Size = Vector3.new(crackLen, 0.08, 0.14)
					crack.CFrame = primary.CFrame * relCF
					crack.Parent = model
				end
			else
				local halfX = math.max(0.4, sz.X * 0.26)
				local halfY = math.max(0.4, sz.Y * 0.24)
				local faceZ = sz.Z * 0.5 + 0.04
				local crackOffsets = {
					CFrame.new(-halfX * 0.6, halfY * 0.35, faceZ) * CFrame.Angles(0, 0, math.rad(28)),
					CFrame.new(halfX * 0.45, -halfY * 0.2, -faceZ) * CFrame.Angles(0, 0, math.rad(-34)),
					CFrame.new(0, 0, faceZ) * CFrame.Angles(0, 0, math.rad(55)),
				}
				for idx, relCF in crackOffsets do
					local crack = Instance.new("Part")
					crack.Name = string.format("WearCrack_%d", idx)
					crack.Anchored = true
					crack.CanCollide = false
					crack.CanQuery = false
					crack.CanTouch = false
					crack.CastShadow = false
					crack.Material = Enum.Material.Slate
					crack.Color = Color3.fromRGB(14, 12, 12)
					crack.Size = Vector3.new(crackLen, 0.14, 0.08)
					crack.CFrame = primary.CFrame * relCF
					crack.Parent = model
				end
			end
		end
	end
end

function Visuals.SetDoorOpen(model: Model, isOpen: boolean)
	model:SetAttribute("DoorOpen", isOpen)
	local doorPanel = model:FindFirstChild("DoorPanel")
	if doorPanel ~= nil and doorPanel:IsA("BasePart") then
		local closedAttr = doorPanel:GetAttribute("ClosedCFrame")
		local openAttr = doorPanel:GetAttribute("OpenCFrame")
		if typeof(closedAttr) == "CFrame" and typeof(openAttr) == "CFrame" then
			doorPanel.CFrame = if isOpen then openAttr else closedAttr
		end
		doorPanel.CanCollide = not isOpen
		doorPanel.CanQuery = not isOpen
	end
end

function Visuals.AttachDoorPanel(model: Model, worldCF: CFrame, tier: BuildTier, isOpen: boolean?): BasePart
	local existing = model:FindFirstChild("DoorPanel")
	if existing ~= nil then
		existing:Destroy()
	end

	local tierCfg = BuildingConfig.Tiers[tier] or BuildingConfig.Tiers.wood
	local closedCF = worldCF * CFrame.new(0, 3.775, 0)
	local hingeCF = worldCF * CFrame.new(-2.45, 3.775, 0)
	local openCF = hingeCF * CFrame.Angles(0, math.rad(95), 0) * CFrame.new(2.45, 0, 0)

	local doorPanel = Instance.new("Part")
	doorPanel.Name = "DoorPanel"
	doorPanel.Size = Vector3.new(4.9, 7.55, 0.35)
	doorPanel.CFrame = closedCF
	doorPanel.Anchored = true
	doorPanel.TopSurface = Enum.SurfaceType.Smooth
	doorPanel.BottomSurface = Enum.SurfaceType.Smooth
	doorPanel.Material = tierCfg.Material
	doorPanel.Color = tierCfg.Color:Lerp(Color3.new(0, 0, 0), 0.18)
	doorPanel:SetAttribute("ClosedCFrame", closedCF)
	doorPanel:SetAttribute("OpenCFrame", openCF)
	doorPanel.Parent = model

	model:SetAttribute("HasDoor", true)
	Visuals.SetDoorOpen(model, isOpen == true)
	return doorPanel
end

function Visuals.SetGhostColor(model: Model, color: Color3)
	for _, child in model:GetDescendants() do
		if child:IsA("BasePart") then
			child.Color = color
			child.Transparency = 0.5
		end
	end
end

return Visuals
