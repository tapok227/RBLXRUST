--!strict
-- Greybox-модели NPC (охранник, животные) и HP-билборд.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

type NPCConfig = Types.NPCConfig

local function createPrimitivePart(
	parent: Instance,
	name: string,
	className: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	canCollide: boolean,
	massless: boolean
): BasePart
	local part: BasePart
	if className == "WedgePart" then
		part = Instance.new("WedgePart")
	else
		part = Instance.new("Part")
	end
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.Anchored = false
	part.CanCollide = canCollide
	part.Massless = massless
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function weldParts(root: BasePart, part: BasePart)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = part
	weld.Parent = part
end

local function attachHpBillboard(head: BasePart, cfg: NPCConfig, studsOffset: Vector3): (BillboardGui, Frame, TextLabel)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "HpBillboard"
	billboard.Adornee = head
	billboard.Size = UDim2.fromOffset(116, 34)
	billboard.StudsOffset = studsOffset
	billboard.AlwaysOnTop = false
	billboard.MaxDistance = 95
	billboard.Enabled = false
	billboard.Parent = head

	local bg = Instance.new("Frame")
	bg.Name = "Container"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
	bg.BackgroundTransparency = 0.2
	bg.BorderSizePixel = 0
	bg.Parent = billboard

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = bg

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "NameLabel"
	nameLabel.Position = UDim2.fromOffset(4, 1)
	nameLabel.Size = UDim2.new(1, -8, 0, 14)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextSize = 11
	nameLabel.TextColor3 = Color3.fromRGB(240, 240, 245)
	nameLabel.Text = cfg.DisplayName
	nameLabel.Parent = bg

	local barBg = Instance.new("Frame")
	barBg.Name = "BarBg"
	barBg.Position = UDim2.fromOffset(5, 17)
	barBg.Size = UDim2.new(1, -10, 0, 12)
	barBg.BackgroundColor3 = Color3.fromRGB(45, 45, 52)
	barBg.BorderSizePixel = 0
	barBg.Parent = bg

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 3)
	barCorner.Parent = barBg

	local fill = Instance.new("Frame")
	fill.Name = "HpFill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(80, 205, 95)
	fill.BorderSizePixel = 0
	fill.Parent = barBg

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 3)
	fillCorner.Parent = fill

	local hpLabel = Instance.new("TextLabel")
	hpLabel.Name = "HpLabel"
	hpLabel.Size = UDim2.fromScale(1, 1)
	hpLabel.BackgroundTransparency = 1
	hpLabel.ZIndex = 2
	hpLabel.Font = Enum.Font.GothamBold
	hpLabel.TextSize = 10
	hpLabel.TextColor3 = Color3.new(1, 1, 1)
	hpLabel.TextStrokeTransparency = 0.45
	hpLabel.Text = string.format("%d / %d", cfg.MaxHealth, cfg.MaxHealth)
	hpLabel.Parent = barBg

	return billboard, fill, hpLabel
end

local function buildGuardModel(
	npcId: string,
	cfg: NPCConfig,
	spawnPos: Vector3
): (Model, Humanoid, BasePart, BasePart, BasePart?, BillboardGui, Frame, TextLabel)
	local model = Instance.new("Model")
	model.Name = npcId

	local rootCF = CFrame.new(spawnPos + Vector3.new(0, 3.0, 0))
	local hrp = createPrimitivePart(
		model,
		"HumanoidRootPart",
		"Part",
		Vector3.new(2, 2, 1),
		rootCF,
		cfg.PrimaryColor,
		Enum.Material.SmoothPlastic,
		false,
		false
	)
	hrp.Transparency = 1
	hrp.RootPriority = 1

	local torso = createPrimitivePart(
		model,
		"Torso",
		"Part",
		Vector3.new(2, 2, 1),
		rootCF,
		cfg.PrimaryColor,
		Enum.Material.Fabric,
		true,
		true
	)
	weldParts(hrp, torso)

	local vest = createPrimitivePart(
		model,
		"Vest",
		"Part",
		Vector3.new(2.15, 1.45, 1.18),
		rootCF * CFrame.new(0, 0.1, 0),
		cfg.SecondaryColor,
		Enum.Material.Metal,
		false,
		true
	)
	weldParts(hrp, vest)

	local leftArm = createPrimitivePart(
		model,
		"LeftArm",
		"Part",
		Vector3.new(0.85, 1.9, 0.85),
		rootCF * CFrame.new(-1.48, 0.05, 0),
		cfg.PrimaryColor,
		Enum.Material.Fabric,
		false,
		true
	)
	weldParts(hrp, leftArm)

	local rightArm = createPrimitivePart(
		model,
		"RightArm",
		"Part",
		Vector3.new(0.85, 1.9, 0.85),
		rootCF * CFrame.new(1.42, 0.2, -0.45) * CFrame.Angles(math.rad(75), 0, 0),
		cfg.PrimaryColor,
		Enum.Material.Fabric,
		false,
		true
	)
	weldParts(hrp, rightArm)

	local leftLeg = createPrimitivePart(
		model,
		"LeftLeg",
		"Part",
		Vector3.new(0.9, 2.0, 0.9),
		rootCF * CFrame.new(-0.55, -2.0, 0),
		cfg.SecondaryColor,
		Enum.Material.Fabric,
		false,
		true
	)
	weldParts(hrp, leftLeg)

	local rightLeg = createPrimitivePart(
		model,
		"RightLeg",
		"Part",
		Vector3.new(0.9, 2.0, 0.9),
		rootCF * CFrame.new(0.55, -2.0, 0),
		cfg.SecondaryColor,
		Enum.Material.Fabric,
		false,
		true
	)
	weldParts(hrp, rightLeg)

	local headColor = if cfg.Id == "rt_scientist" then cfg.PrimaryColor else Color3.fromRGB(220, 185, 150)
	local head = createPrimitivePart(
		model,
		"Head",
		"Part",
		Vector3.new(1.3, 1.3, 1.3),
		rootCF * CFrame.new(0, 1.7, 0),
		headColor,
		Enum.Material.SmoothPlastic,
		true,
		true
	)
	weldParts(hrp, head)

	local helmet = createPrimitivePart(
		model,
		"Helmet",
		"Part",
		Vector3.new(1.48, 0.55, 1.48),
		rootCF * CFrame.new(0, 2.22, 0),
		cfg.SecondaryColor,
		Enum.Material.Metal,
		false,
		true
	)
	weldParts(hrp, helmet)

	local visor = createPrimitivePart(
		model,
		"Visor",
		"WedgePart",
		Vector3.new(1.18, 0.44, 0.35),
		rootCF * CFrame.new(0, 1.82, -0.68),
		cfg.AccentColor,
		Enum.Material.Neon,
		false,
		true
	)
	weldParts(hrp, visor)

	local gunBody = createPrimitivePart(
		model,
		"GunBody",
		"Part",
		Vector3.new(0.28, 0.4, 1.55),
		rootCF * CFrame.new(1.32, 0.25, -1.25),
		Color3.fromRGB(40, 42, 46),
		Enum.Material.Metal,
		false,
		true
	)
	weldParts(hrp, gunBody)

	local gunBarrel = createPrimitivePart(
		model,
		"GunBarrel",
		"Part",
		Vector3.new(0.14, 0.14, 1.0),
		rootCF * CFrame.new(1.32, 0.32, -2.35),
		Color3.fromRGB(28, 30, 34),
		Enum.Material.Metal,
		false,
		true
	)
	weldParts(hrp, gunBarrel)

	local muzzle = createPrimitivePart(
		model,
		"Muzzle",
		"Part",
		Vector3.new(0.18, 0.18, 0.18),
		rootCF * CFrame.new(1.32, 0.32, -2.95),
		cfg.AccentColor,
		Enum.Material.SmoothPlastic,
		false,
		true
	)
	muzzle.Transparency = 1
	muzzle.CanQuery = false
	muzzle.CanTouch = false
	weldParts(hrp, muzzle)

	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.MaxHealth = cfg.MaxHealth
	humanoid.Health = cfg.MaxHealth
	humanoid.WalkSpeed = cfg.WalkSpeed
	humanoid.JumpPower = 0
	humanoid.HipHeight = 2.0
	humanoid.AutoRotate = true
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	humanoid.Parent = model

	model.PrimaryPart = hrp
	local billboard, hpFill, hpLabel = attachHpBillboard(head, cfg, Vector3.new(0, 1.9, 0))

	return model, humanoid, hrp, head, muzzle, billboard, hpFill, hpLabel
end

local function buildAnimalModel(
	npcId: string,
	cfg: NPCConfig,
	spawnPos: Vector3
): (Model, Humanoid, BasePart, BasePart, BillboardGui, Frame, TextLabel)
	local model = Instance.new("Model")
	model.Name = npcId

	local s = cfg.Scale
	local rootCF = CFrame.new(spawnPos + Vector3.new(0, 2.1 * s, 0))
	local hrp = createPrimitivePart(
		model,
		"HumanoidRootPart",
		"Part",
		Vector3.new(2.0 * s, 1.6 * s, 3.0 * s),
		rootCF,
		cfg.PrimaryColor,
		Enum.Material.SmoothPlastic,
		false,
		false
	)
	hrp.Transparency = 1
	hrp.RootPriority = 1

	local body = createPrimitivePart(
		model,
		"Body",
		"Part",
		Vector3.new(1.65 * s, 1.4 * s, 3.1 * s),
		rootCF * CFrame.new(0, 0.2 * s, 0),
		cfg.PrimaryColor,
		Enum.Material.SmoothPlastic,
		true,
		true
	)
	weldParts(hrp, body)

	local legOffsets = {
		{ Name = "LegFL", Offset = Vector3.new(-0.55 * s, -1.3 * s, -1.05 * s) },
		{ Name = "LegFR", Offset = Vector3.new(0.55 * s, -1.3 * s, -1.05 * s) },
		{ Name = "LegBL", Offset = Vector3.new(-0.55 * s, -1.3 * s, 1.05 * s) },
		{ Name = "LegBR", Offset = Vector3.new(0.55 * s, -1.3 * s, 1.05 * s) },
	}
	for _, legDef in legOffsets do
		local leg = createPrimitivePart(
			model,
			legDef.Name,
			"Part",
			Vector3.new(0.46 * s, 1.6 * s, 0.46 * s),
			rootCF * CFrame.new(legDef.Offset),
			cfg.SecondaryColor,
			Enum.Material.SmoothPlastic,
			false,
			true
		)
		weldParts(hrp, leg)
	end

	local headOffsetY = if cfg.Id == "deer" then 1.15 * s else 0.45 * s
	local headOffsetZ = if cfg.Id == "deer" then -1.85 * s else -1.95 * s

	local neck = createPrimitivePart(
		model,
		"Neck",
		"WedgePart",
		Vector3.new(0.95 * s, 0.9 * s, 1.05 * s),
		rootCF * CFrame.new(0, (0.55 + (if cfg.Id == "deer" then 0.35 else 0)) * s, -1.45 * s),
		cfg.PrimaryColor,
		Enum.Material.SmoothPlastic,
		false,
		true
	)
	weldParts(hrp, neck)

	local head = createPrimitivePart(
		model,
		"Head",
		"Part",
		Vector3.new(1.05 * s, 0.95 * s, 1.15 * s),
		rootCF * CFrame.new(0, headOffsetY, headOffsetZ),
		cfg.PrimaryColor,
		Enum.Material.SmoothPlastic,
		true,
		true
	)
	weldParts(hrp, head)

	local snout = createPrimitivePart(
		model,
		"Snout",
		"Part",
		Vector3.new(0.62 * s, 0.52 * s, 0.65 * s),
		rootCF * CFrame.new(0, headOffsetY - 0.16 * s, headOffsetZ - 0.72 * s),
		cfg.SecondaryColor,
		Enum.Material.SmoothPlastic,
		false,
		true
	)
	weldParts(hrp, snout)

	local tail = createPrimitivePart(
		model,
		"Tail",
		"WedgePart",
		Vector3.new(0.32 * s, 0.38 * s, 0.75 * s),
		rootCF * CFrame.new(0, 0.45 * s, 1.82 * s) * CFrame.Angles(math.rad(-25), math.rad(180), 0),
		cfg.SecondaryColor,
		Enum.Material.SmoothPlastic,
		false,
		true
	)
	weldParts(hrp, tail)

	if cfg.Id == "deer" then
		for _, side in { -1, 1 } do
			local stem = createPrimitivePart(
				model,
				if side < 0 then "AntlerL" else "AntlerR",
				"Part",
				Vector3.new(0.14 * s, 0.9 * s, 0.14 * s),
				rootCF
					* CFrame.new(0.32 * side * s, headOffsetY + 0.85 * s, headOffsetZ)
					* CFrame.Angles(0, 0, math.rad(-18 * side)),
				cfg.AccentColor,
				Enum.Material.Wood,
				false,
				true
			)
			weldParts(hrp, stem)

			local prong = createPrimitivePart(
				model,
				if side < 0 then "AntlerProngL" else "AntlerProngR",
				"Part",
				Vector3.new(0.12 * s, 0.5 * s, 0.12 * s),
				rootCF
					* CFrame.new(0.48 * side * s, headOffsetY + 1.05 * s, headOffsetZ - 0.22 * s)
					* CFrame.Angles(math.rad(-35), 0, math.rad(-10 * side)),
				cfg.AccentColor,
				Enum.Material.Wood,
				false,
				true
			)
			weldParts(hrp, prong)
		end
	elseif cfg.Id == "boar" then
		for _, side in { -1, 1 } do
			local tusk = createPrimitivePart(
				model,
				if side < 0 then "TuskL" else "TuskR",
				"WedgePart",
				Vector3.new(0.14 * s, 0.38 * s, 0.28 * s),
				rootCF * CFrame.new(0.28 * side * s, headOffsetY - 0.12 * s, headOffsetZ - 1.0 * s),
				cfg.AccentColor,
				Enum.Material.SmoothPlastic,
				false,
				true
			)
			weldParts(hrp, tusk)
		end
	elseif cfg.Id == "wolf" then
		for _, side in { -1, 1 } do
			local ear = createPrimitivePart(
				model,
				if side < 0 then "EarL" else "EarR",
				"WedgePart",
				Vector3.new(0.22 * s, 0.42 * s, 0.26 * s),
				rootCF * CFrame.new(0.32 * side * s, headOffsetY + 0.62 * s, headOffsetZ + 0.18 * s),
				cfg.PrimaryColor,
				Enum.Material.SmoothPlastic,
				false,
				true
			)
			weldParts(hrp, ear)

			local eye = createPrimitivePart(
				model,
				if side < 0 then "EyeL" else "EyeR",
				"Part",
				Vector3.new(0.14 * s, 0.14 * s, 0.14 * s),
				rootCF * CFrame.new(0.26 * side * s, headOffsetY + 0.14 * s, headOffsetZ - 0.54 * s),
				cfg.AccentColor,
				Enum.Material.Neon,
				false,
				true
			)
			weldParts(hrp, eye)
		end
	elseif cfg.Id == "bear" then
		local hump = createPrimitivePart(
			model,
			"ShoulderHump",
			"Part",
			Vector3.new(1.55 * s, 0.55 * s, 1.45 * s),
			rootCF * CFrame.new(0, 0.98 * s, -0.65 * s),
			cfg.SecondaryColor,
			Enum.Material.SmoothPlastic,
			false,
			true
		)
		weldParts(hrp, hump)

		for _, side in { -1, 1 } do
			local ear = createPrimitivePart(
				model,
				if side < 0 then "EarL" else "EarR",
				"Part",
				Vector3.new(0.28 * s, 0.28 * s, 0.22 * s),
				rootCF * CFrame.new(0.42 * side * s, headOffsetY + 0.55 * s, headOffsetZ + 0.15 * s),
				cfg.SecondaryColor,
				Enum.Material.SmoothPlastic,
				false,
				true
			)
			weldParts(hrp, ear)
		end
	end

	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.MaxHealth = cfg.MaxHealth
	humanoid.Health = cfg.MaxHealth
	humanoid.WalkSpeed = cfg.WalkSpeed
	humanoid.JumpPower = 0
	humanoid.HipHeight = 1.3 * s
	humanoid.AutoRotate = true
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	humanoid.Parent = model

	model.PrimaryPart = hrp
	local billboard, hpFill, hpLabel = attachHpBillboard(head, cfg, Vector3.new(0, 1.65 * s, 0))

	return model, humanoid, hrp, head, billboard, hpFill, hpLabel
end

local NpcModels = {}

NpcModels.BuildGuardModel = buildGuardModel
NpcModels.BuildAnimalModel = buildAnimalModel

return NpcModels
