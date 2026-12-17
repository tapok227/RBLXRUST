--!strict
-- Greybox-модели хаба торговцев: NPC-торговец, вывески, станции (переработчик, стол исследований).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

type VendorConfig = Types.VendorConfig

local function createPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	material: Enum.Material,
	color: Color3,
	canCollide: boolean
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Anchored = true
	part.CanCollide = canCollide
	part.CanQuery = true
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = material
	part.Color = color
	part.Parent = parent
	return part
end

local function createWedge(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	material: Enum.Material,
	color: Color3,
	canCollide: boolean
): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Name = name
	wedge.Size = size
	wedge.CFrame = cf
	wedge.Anchored = true
	wedge.CanCollide = canCollide
	wedge.CanQuery = true
	wedge.CanTouch = false
	wedge.TopSurface = Enum.SurfaceType.Smooth
	wedge.BottomSurface = Enum.SurfaceType.Smooth
	wedge.Material = material
	wedge.Color = color
	wedge.Parent = parent
	return wedge
end

local function createSignBoard(parent: Instance, name: string, cf: CFrame, text: string, accent: Color3)
	local signModel = Instance.new("Model")
	signModel.Name = name
	signModel.Parent = parent

	createPart(
		signModel,
		"PostLeft",
		Vector3.new(0.45, 7.0, 0.45),
		cf * CFrame.new(-4.8, 3.5, 0),
		Enum.Material.Metal,
		Color3.fromRGB(58, 62, 70),
		true
	)
	createPart(
		signModel,
		"PostRight",
		Vector3.new(0.45, 7.0, 0.45),
		cf * CFrame.new(4.8, 3.5, 0),
		Enum.Material.Metal,
		Color3.fromRGB(58, 62, 70),
		true
	)
	local board = createPart(
		signModel,
		"Board",
		Vector3.new(10.6, 2.8, 0.4),
		cf * CFrame.new(0, 6.2, 0),
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(28, 30, 38),
		true
	)
	createPart(
		signModel,
		"Trim",
		Vector3.new(10.8, 0.3, 0.46),
		cf * CFrame.new(0, 7.65, 0),
		Enum.Material.Neon,
		accent,
		false
	)

	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local sg = Instance.new("SurfaceGui")
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.Parent = board

		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.TextScaled = true
		label.TextColor3 = Color3.fromRGB(242, 244, 250)
		label.Text = text
		label.Parent = sg
	end
end

local function buildVendorNpc(vendorCfg: VendorConfig, stallCF: CFrame, parent: Instance): Model
	local npcModel = Instance.new("Model")
	npcModel.Name = string.format("Vendor_%s", vendorCfg.Id)
	npcModel:SetAttribute("VendorId", vendorCfg.Id)
	npcModel:SetAttribute("NoBuild", true)

	createPart(
		npcModel,
		"FloorTile",
		Vector3.new(8.2, 0.3, 6.4),
		stallCF * CFrame.new(0, 0.15, 0),
		Enum.Material.Slate,
		Color3.fromRGB(54, 58, 66),
		true
	)

	local counter = createPart(
		npcModel,
		"Counter",
		Vector3.new(7.4, 3.2, 2.2),
		stallCF * CFrame.new(0, 1.9, 1.4),
		Enum.Material.WoodPlanks,
		Color3.fromRGB(115, 86, 58),
		true
	)
	npcModel.PrimaryPart = counter

	createPart(
		npcModel,
		"AccentTrim",
		Vector3.new(7.6, 0.3, 2.4),
		stallCF * CFrame.new(0, 3.45, 1.4),
		Enum.Material.Neon,
		vendorCfg.AccentColor,
		false
	)

	-- Canopy frame (Part + WedgePart only)
	createPart(
		npcModel,
		"PostBackLeft",
		Vector3.new(0.45, 7.6, 0.45),
		stallCF * CFrame.new(-3.4, 4.1, -2.4),
		Enum.Material.Metal,
		Color3.fromRGB(64, 68, 76),
		true
	)
	createPart(
		npcModel,
		"PostBackRight",
		Vector3.new(0.45, 7.6, 0.45),
		stallCF * CFrame.new(3.4, 4.1, -2.4),
		Enum.Material.Metal,
		Color3.fromRGB(64, 68, 76),
		true
	)
	createPart(
		npcModel,
		"PostFrontLeft",
		Vector3.new(0.4, 7.0, 0.4),
		stallCF * CFrame.new(-3.4, 3.8, 2.4),
		Enum.Material.Metal,
		Color3.fromRGB(64, 68, 76),
		true
	)
	createPart(
		npcModel,
		"PostFrontRight",
		Vector3.new(0.4, 7.0, 0.4),
		stallCF * CFrame.new(3.4, 3.8, 2.4),
		Enum.Material.Metal,
		Color3.fromRGB(64, 68, 76),
		true
	)
	createWedge(
		npcModel,
		"Canopy",
		Vector3.new(7.8, 1.3, 5.6),
		stallCF * CFrame.new(0, 8.0, 0) * CFrame.Angles(0, math.rad(180), 0),
		Enum.Material.SmoothPlastic,
		vendorCfg.AccentColor,
		true
	)

	-- Primitive blocky NPC behind counter
	createPart(
		npcModel,
		"LeftLeg",
		Vector3.new(0.85, 2.0, 0.85),
		stallCF * CFrame.new(-0.5, 1.3, -0.7),
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(48, 52, 62),
		true
	)
	createPart(
		npcModel,
		"RightLeg",
		Vector3.new(0.85, 2.0, 0.85),
		stallCF * CFrame.new(0.5, 1.3, -0.7),
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(48, 52, 62),
		true
	)
	createPart(
		npcModel,
		"Torso",
		Vector3.new(2.0, 2.0, 1.0),
		stallCF * CFrame.new(0, 3.3, -0.7),
		Enum.Material.SmoothPlastic,
		vendorCfg.AccentColor,
		true
	)
	createPart(
		npcModel,
		"LeftArm",
		Vector3.new(0.75, 1.85, 0.75),
		stallCF * CFrame.new(-1.42, 3.35, -0.7),
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(224, 184, 148),
		true
	)
	createPart(
		npcModel,
		"RightArm",
		Vector3.new(0.75, 1.85, 0.75),
		stallCF * CFrame.new(1.42, 3.35, -0.7),
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(224, 184, 148),
		true
	)
	local head = createPart(
		npcModel,
		"Head",
		Vector3.new(1.2, 1.2, 1.2),
		stallCF * CFrame.new(0, 4.95, -0.7),
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(232, 192, 156),
		true
	)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "VendorLabel"
	billboard.Adornee = head
	billboard.Size = UDim2.fromOffset(180, 46)
	billboard.StudsOffset = Vector3.new(0, 2.2, 0)
	billboard.MaxDistance = 48
	billboard.AlwaysOnTop = false
	billboard.Parent = head

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
	bg.BackgroundTransparency = 0.2
	bg.BorderSizePixel = 0
	bg.Parent = billboard

	local bgCorner = Instance.new("UICorner")
	bgCorner.CornerRadius = UDim.new(0, 6)
	bgCorner.Parent = bg

	local nameLbl = Instance.new("TextLabel")
	nameLbl.Position = UDim2.fromOffset(6, 3)
	nameLbl.Size = UDim2.new(1, -12, 0, 20)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = Enum.Font.GothamBold
	nameLbl.TextSize = 14
	nameLbl.TextColor3 = Color3.fromRGB(245, 245, 250)
	nameLbl.Text = vendorCfg.Name
	nameLbl.Parent = bg

	local roleLbl = Instance.new("TextLabel")
	roleLbl.Position = UDim2.fromOffset(6, 23)
	roleLbl.Size = UDim2.new(1, -12, 0, 18)
	roleLbl.BackgroundTransparency = 1
	roleLbl.Font = Enum.Font.GothamMedium
	roleLbl.TextSize = 11
	roleLbl.TextColor3 = vendorCfg.AccentColor
	roleLbl.Text = vendorCfg.RoleTitle
	roleLbl.Parent = bg

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "VendorPrompt"
	prompt.ActionText = "Trade"
	prompt.ObjectText = vendorCfg.Name
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = counter

	npcModel.Parent = parent
	return npcModel
end

local function createStationLabel(adornee: BasePart, titleText: string, subText: string, accent: Color3)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "StationLabel"
	billboard.Adornee = adornee
	billboard.Size = UDim2.fromOffset(180, 44)
	billboard.StudsOffset = Vector3.new(0, 2.5, 0)
	billboard.MaxDistance = 48
	billboard.AlwaysOnTop = false
	billboard.Parent = adornee

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
	bg.BackgroundTransparency = 0.2
	bg.BorderSizePixel = 0
	bg.Parent = billboard

	local bgCorner = Instance.new("UICorner")
	bgCorner.CornerRadius = UDim.new(0, 6)
	bgCorner.Parent = bg

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Position = UDim2.fromOffset(6, 3)
	titleLbl.Size = UDim2.new(1, -12, 0, 19)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBold
	titleLbl.TextSize = 13
	titleLbl.TextColor3 = Color3.fromRGB(245, 245, 250)
	titleLbl.Text = titleText
	titleLbl.Parent = bg

	local subLbl = Instance.new("TextLabel")
	subLbl.Position = UDim2.fromOffset(6, 22)
	subLbl.Size = UDim2.new(1, -12, 0, 18)
	subLbl.BackgroundTransparency = 1
	subLbl.Font = Enum.Font.GothamMedium
	subLbl.TextSize = 11
	subLbl.TextColor3 = accent
	subLbl.Text = subText
	subLbl.Parent = bg
end

local function buildSafeRecyclerModel(cf: CFrame, parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = "SafeRecycler"
	model:SetAttribute("IsRecycler", true)
	model:SetAttribute("StationType", "recycler")
	model:SetAttribute("RecyclerId", "base_safe_recycler")
	model:SetAttribute("RecyclerName", "Safe Recycler (40% Yield)")
	model:SetAttribute("EfficiencyMultiplier", Config.Recycler.SafeEfficiency)
	model:SetAttribute("NoBuild", true)

	createPart(
		model,
		"BaseFrame",
		Vector3.new(4.8, 0.4, 3.6),
		cf * CFrame.new(0, 0.2, 0),
		Enum.Material.DiamondPlate,
		Color3.fromRGB(54, 60, 68),
		true
	)
	local body = createPart(
		model,
		"Body",
		Vector3.new(4.2, 2.4, 3.0),
		cf * CFrame.new(0, 1.6, 0),
		Enum.Material.Metal,
		Color3.fromRGB(78, 108, 134),
		true
	)
	model.PrimaryPart = body

	createPart(
		model,
		"Hopper",
		Vector3.new(2.8, 0.9, 2.2),
		cf * CFrame.new(-0.4, 3.25, 0),
		Enum.Material.Metal,
		Color3.fromRGB(98, 134, 165),
		true
	)
	createPart(
		model,
		"GrinderDrum",
		Vector3.new(1.8, 0.6, 1.6),
		cf * CFrame.new(-0.4, 2.9, 0),
		Enum.Material.DiamondPlate,
		Color3.fromRGB(45, 48, 54),
		true
	)
	createPart(
		model,
		"OutputChute",
		Vector3.new(1.1, 0.9, 1.4),
		cf * CFrame.new(1.9, 1.4, 0),
		Enum.Material.Metal,
		Color3.fromRGB(62, 68, 76),
		true
	)
	createPart(
		model,
		"ControlPanel",
		Vector3.new(1.2, 1.4, 0.4),
		cf * CFrame.new(1.1, 2.1, 1.55),
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(34, 38, 46),
		true
	)
	createPart(
		model,
		"IndicatorLight",
		Vector3.new(0.45, 0.45, 0.45),
		cf * CFrame.new(1.1, 3.05, 1.45),
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(145, 50, 50),
		false
	)

	createStationLabel(body, "SAFE RECYCLER", "40% Yield (No PvP)", Color3.fromRGB(100, 185, 245))
	model.Parent = parent
	return model
end

local function buildSafeResearchTableModel(cf: CFrame, parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = "SafeResearchTable"
	model:SetAttribute("StationType", "research_table")
	model:SetAttribute("IsResearchTable", true)
	model:SetAttribute("TableId", "base_safe_research_table")
	model:SetAttribute("NoBuild", true)

	local tableTop = createPart(
		model,
		"TableTop",
		Vector3.new(4.8, 0.5, 2.9),
		cf * CFrame.new(0, 2.35, 0),
		Enum.Material.WoodPlanks,
		Color3.fromRGB(132, 92, 54),
		true
	)
	model.PrimaryPart = tableTop

	createPart(
		model,
		"LeftLeg",
		Vector3.new(0.55, 2.1, 2.5),
		cf * CFrame.new(-1.95, 1.05, 0),
		Enum.Material.Metal,
		Color3.fromRGB(65, 72, 82),
		true
	)
	createPart(
		model,
		"RightLeg",
		Vector3.new(0.55, 2.1, 2.5),
		cf * CFrame.new(1.95, 1.05, 0),
		Enum.Material.Metal,
		Color3.fromRGB(65, 72, 82),
		true
	)
	createPart(
		model,
		"BlueprintPad",
		Vector3.new(2.4, 0.08, 1.7),
		cf * CFrame.new(-0.3, 2.64, 0),
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(44, 118, 210),
		false
	)
	createPart(
		model,
		"LampPost",
		Vector3.new(0.22, 1.4, 0.22),
		cf * CFrame.new(1.65, 3.3, 0.9),
		Enum.Material.Metal,
		Color3.fromRGB(65, 72, 82),
		true
	)
	createPart(
		model,
		"LampHead",
		Vector3.new(0.75, 0.35, 0.55),
		cf * CFrame.new(1.45, 4.0, 0.75),
		Enum.Material.Neon,
		Color3.fromRGB(255, 224, 130),
		false
	)

	createStationLabel(tableTop, "RESEARCH TABLE", "Learn Blueprints (Scrap)", Color3.fromRGB(100, 175, 255))
	model.Parent = parent
	return model
end

local VendorModels = {}

VendorModels.CreatePart = createPart
VendorModels.CreateSignBoard = createSignBoard
VendorModels.BuildVendorNpc = buildVendorNpc
VendorModels.BuildSafeRecyclerModel = buildSafeRecyclerModel
VendorModels.BuildSafeResearchTableModel = buildSafeResearchTableModel

return VendorModels
