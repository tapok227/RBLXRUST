--!strict
-- Запасные greybox-модели оружия/снарядов и клонирование шаблонов из Assets.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Ammo = require(ReplicatedStorage.Shared.configs.Ammo)
local State = require(script.Parent.ProjectileState)

local VFX_FOLDER_NAME = State.VFX_FOLDER_NAME

local FallbackModels = {}

local function getVfxFolder(): Folder
	if State.vfxFolder ~= nil and State.vfxFolder.Parent ~= nil then
		return State.vfxFolder
	end
	local existing = Workspace:FindFirstChild(VFX_FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		State.vfxFolder = existing
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = VFX_FOLDER_NAME
	folder.Parent = Workspace
	State.vfxFolder = folder
	return folder
end

local function buildFallbackRocketLauncher(): Model
	local launcher = Instance.new("Model")
	launcher.Name = "RocketLauncher"

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.35, 0.75, 0.35)
	handle.CFrame = CFrame.new(0, 0, 0)
	handle.Material = Enum.Material.Metal
	handle.Color = Color3.fromRGB(45, 48, 52)
	handle.Anchored = false
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true
	handle.TopSurface = Enum.SurfaceType.Smooth
	handle.BottomSurface = Enum.SurfaceType.Smooth
	handle.Parent = launcher

	local function addPart(name: string, shape: Enum.PartType, size: Vector3, cf: CFrame, color: Color3)
		local part = Instance.new("Part")
		part.Name = name
		part.Shape = shape
		part.Size = size
		part.CFrame = cf
		part.Material = Enum.Material.Metal
		part.Color = color
		part.Anchored = false
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = launcher

		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = part
		weld.Parent = part
	end

	addPart(
		"Tube",
		Enum.PartType.Cylinder,
		Vector3.new(3.8, 0.72, 0.72),
		CFrame.new(0, 0.55, -0.1) * CFrame.Angles(0, math.rad(90), 0),
		Color3.fromRGB(82, 96, 68)
	)
	addPart(
		"MuzzleRing",
		Enum.PartType.Cylinder,
		Vector3.new(0.26, 0.82, 0.82),
		CFrame.new(0, 0.55, -1.9) * CFrame.Angles(0, math.rad(90), 0),
		Color3.fromRGB(42, 45, 48)
	)
	addPart(
		"ExhaustBell",
		Enum.PartType.Cylinder,
		Vector3.new(0.34, 0.86, 0.86),
		CFrame.new(0, 0.55, 1.72) * CFrame.Angles(0, math.rad(90), 0),
		Color3.fromRGB(42, 45, 48)
	)
	addPart(
		"SightRail",
		Enum.PartType.Block,
		Vector3.new(0.14, 0.28, 0.6),
		CFrame.new(-0.28, 0.92, -0.55),
		Color3.fromRGB(36, 38, 42)
	)

	launcher.PrimaryPart = handle
	launcher.WorldPivot = handle.CFrame
	return launcher
end

local function buildFallbackRocket(): Model
	local rocket = Instance.new("Model")
	rocket.Name = "Rocket"

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(0.36, 0.36, 1.8)
	body.CFrame = CFrame.new(0, 0, 0)
	body.Transparency = 1
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	body.Massless = true
	body.CastShadow = false
	body.Parent = rocket

	local shaft = Instance.new("Part")
	shaft.Name = "Shaft"
	shaft.Shape = Enum.PartType.Cylinder
	shaft.Size = Vector3.new(1.45, 0.32, 0.32)
	shaft.CFrame = CFrame.new(0, 0, 0.05) * CFrame.Angles(0, math.rad(90), 0)
	shaft.Material = Enum.Material.Metal
	shaft.Color = Color3.fromRGB(92, 102, 92)
	shaft.Anchored = true
	shaft.CanCollide = false
	shaft.CanQuery = false
	shaft.CanTouch = false
	shaft.Massless = true
	shaft.Parent = rocket

	local warhead = Instance.new("Part")
	warhead.Name = "Warhead"
	warhead.Shape = Enum.PartType.Ball
	warhead.Size = Vector3.new(0.36, 0.36, 0.36)
	warhead.CFrame = CFrame.new(0, 0, -0.72)
	warhead.Material = Enum.Material.Metal
	warhead.Color = Color3.fromRGB(195, 52, 42)
	warhead.Anchored = true
	warhead.CanCollide = false
	warhead.CanQuery = false
	warhead.CanTouch = false
	warhead.Massless = true
	warhead.Parent = rocket

	local thruster = Instance.new("Part")
	thruster.Name = "ThrusterGlow"
	thruster.Shape = Enum.PartType.Ball
	thruster.Size = Vector3.new(0.26, 0.26, 0.26)
	thruster.CFrame = CFrame.new(0, 0, 0.8)
	thruster.Material = Enum.Material.Neon
	thruster.Color = Color3.fromRGB(255, 145, 40)
	thruster.Anchored = true
	thruster.CanCollide = false
	thruster.CanQuery = false
	thruster.CanTouch = false
	thruster.Massless = true
	thruster.CastShadow = false
	thruster.Parent = rocket

	local trailTop = Instance.new("Attachment")
	trailTop.Name = "TrailTop"
	trailTop.Position = Vector3.new(0, 0.14, 0.82)
	trailTop.Parent = body

	local trailBottom = Instance.new("Attachment")
	trailBottom.Name = "TrailBottom"
	trailBottom.Position = Vector3.new(0, -0.14, 0.82)
	trailBottom.Parent = body

	local trail = Instance.new("Trail")
	trail.Name = "FlightTrail"
	trail.Attachment0 = trailTop
	trail.Attachment1 = trailBottom
	trail.Lifetime = 0.65
	trail.MinLength = 0.1
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 175, 70), Color3.fromRGB(200, 200, 205))
	trail.Transparency = NumberSequence.new(0.15, 1)
	trail.Parent = body

	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "SmokeEmitter"
	smoke.Color = ColorSequence.new(Color3.fromRGB(195, 195, 200), Color3.fromRGB(120, 120, 125))
	smoke.Size = NumberSequence.new(0.45, 1.4)
	smoke.Transparency = NumberSequence.new(0.35, 1)
	smoke.Lifetime = NumberRange.new(0.45, 0.85)
	smoke.Rate = 45
	smoke.Speed = NumberRange.new(1, 3)
	smoke.Parent = thruster

	rocket.PrimaryPart = body
	rocket.WorldPivot = body.CFrame
	return rocket
end

local function buildFallbackArrow(): Model
	local arrow = Instance.new("Model")
	arrow.Name = "Arrow"

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(0.14, 0.14, 2.2)
	body.CFrame = CFrame.new(0, 0, 0)
	body.Transparency = 1
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	body.Massless = true
	body.CastShadow = false
	body.Parent = arrow

	local shaft = Instance.new("Part")
	shaft.Name = "Shaft"
	shaft.Shape = Enum.PartType.Cylinder
	shaft.Size = Vector3.new(2.0, 0.08, 0.08)
	shaft.CFrame = CFrame.new(0, 0, 0.02) * CFrame.Angles(0, math.rad(90), 0)
	shaft.Material = Enum.Material.Wood
	shaft.Color = Color3.fromRGB(160, 112, 62)
	shaft.Anchored = true
	shaft.CanCollide = false
	shaft.CanQuery = false
	shaft.CanTouch = false
	shaft.Massless = true
	shaft.Parent = arrow

	local tip = Instance.new("WedgePart")
	tip.Name = "Arrowhead"
	tip.Size = Vector3.new(0.14, 0.14, 0.3)
	tip.CFrame = CFrame.new(0, 0, -1.08)
	tip.Material = Enum.Material.Metal
	tip.Color = Color3.fromRGB(72, 78, 86)
	tip.Anchored = true
	tip.CanCollide = false
	tip.CanQuery = false
	tip.CanTouch = false
	tip.Massless = true
	tip.Parent = arrow

	local fletchA = Instance.new("Part")
	fletchA.Name = "FletchA"
	fletchA.Size = Vector3.new(0.03, 0.22, 0.38)
	fletchA.CFrame = CFrame.new(0, 0, 0.82) * CFrame.Angles(0, 0, math.rad(45))
	fletchA.Material = Enum.Material.Fabric
	fletchA.Color = Color3.fromRGB(220, 65, 55)
	fletchA.Anchored = true
	fletchA.CanCollide = false
	fletchA.CanQuery = false
	fletchA.CanTouch = false
	fletchA.Massless = true
	fletchA.Parent = arrow

	local fletchB = Instance.new("Part")
	fletchB.Name = "FletchB"
	fletchB.Size = Vector3.new(0.03, 0.22, 0.38)
	fletchB.CFrame = CFrame.new(0, 0, 0.82) * CFrame.Angles(0, 0, math.rad(-45))
	fletchB.Material = Enum.Material.Fabric
	fletchB.Color = Color3.fromRGB(240, 240, 245)
	fletchB.Anchored = true
	fletchB.CanCollide = false
	fletchB.CanQuery = false
	fletchB.CanTouch = false
	fletchB.Massless = true
	fletchB.Parent = arrow

	local trailTop = Instance.new("Attachment")
	trailTop.Name = "TrailTop"
	trailTop.Position = Vector3.new(0, 0.06, 0.9)
	trailTop.Parent = body

	local trailBottom = Instance.new("Attachment")
	trailBottom.Name = "TrailBottom"
	trailBottom.Position = Vector3.new(0, -0.06, 0.9)
	trailBottom.Parent = body

	local trail = Instance.new("Trail")
	trail.Name = "FlightTrail"
	trail.Attachment0 = trailTop
	trail.Attachment1 = trailBottom
	trail.Lifetime = 0.35
	trail.MinLength = 0.08
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 245, 210), Color3.fromRGB(220, 220, 230))
	trail.Transparency = NumberSequence.new(0.2, 1)
	trail.Parent = body

	arrow.PrimaryPart = body
	arrow.WorldPivot = body.CFrame
	return arrow
end

local function buildFallbackGrenade(isEmp: boolean): Model
	local grenade = Instance.new("Model")
	grenade.Name = if isEmp then "FallbackEmpGrenade" else "FallbackSmokeGrenade"

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Shape = Enum.PartType.Cylinder
	body.Size = Vector3.new(0.85, 0.55, 0.55)
	body.CFrame = CFrame.Angles(0, 0, math.rad(90))
	body.Material = Enum.Material.Metal
	body.Color = if isEmp then Color3.fromRGB(36, 62, 94) else Color3.fromRGB(85, 92, 98)
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	body.Massless = true
	body.Parent = grenade

	local band = Instance.new("Part")
	band.Name = "Band"
	band.Shape = Enum.PartType.Cylinder
	band.Size = Vector3.new(0.2, 0.6, 0.6)
	band.CFrame = CFrame.Angles(0, 0, math.rad(90))
	band.Material = Enum.Material.Neon
	band.Color = if isEmp then Color3.fromRGB(65, 200, 255) else Color3.fromRGB(210, 215, 220)
	band.Anchored = true
	band.CanCollide = false
	band.CanQuery = false
	band.CanTouch = false
	band.Massless = true
	band.Parent = grenade

	grenade.PrimaryPart = body
	grenade.WorldPivot = body.CFrame
	return grenade
end

-- Пуля огнестрела: тонкий неоновый трассер вдоль скорости (модель смотрит по -Z).
local function buildFallbackBullet(): Model
	local bullet = Instance.new("Model")
	bullet.Name = "Bullet"
	local streak = Instance.new("Part")
	streak.Name = "Tracer"
	streak.Size = Vector3.new(0.08, 0.08, 4)
	streak.CFrame = CFrame.new(0, 0, 2)
	streak.Material = Enum.Material.Neon
	streak.Color = Color3.fromRGB(255, 225, 140)
	streak.Transparency = 0.2
	streak.CastShadow = false
	streak.Parent = bullet
	bullet.PrimaryPart = streak
	bullet.WorldPivot = CFrame.new()
	return bullet
end

local function cloneLauncherTemplate(): Model
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local weapons = if assets then assets:FindFirstChild("Weapons") else nil
	local template = if weapons then weapons:FindFirstChild("RocketLauncher") else nil
	local model = if template and template:IsA("Model") then template:Clone() else buildFallbackRocketLauncher()

	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = false
			desc.CanCollide = false
			desc.CanQuery = false
			desc.CanTouch = false
			desc.Massless = true
		end
	end
	return model
end

local function cloneProjectileTemplate(projectileConfigId: string): Model
	if projectileConfigId == "emp_grenade" then
		return buildFallbackGrenade(true)
	elseif projectileConfigId == "smoke_grenade" then
		return buildFallbackGrenade(false)
	end
	local isArrow = projectileConfigId == "arrow"
	local isBullet = Ammo[projectileConfigId] ~= nil
	local assetName = if isArrow then "Arrow" elseif isBullet then "Bullet" else "Rocket"
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local projectiles = if assets then assets:FindFirstChild("Projectiles") else nil
	local template = if projectiles then projectiles:FindFirstChild(assetName) else nil
	local model = if template and template:IsA("Model")
		then template:Clone()
		elseif isArrow then buildFallbackArrow()
		elseif isBullet then buildFallbackBullet()
		else buildFallbackRocket()

	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanQuery = false
			desc.CanTouch = false
			desc.Massless = true
		end
	end
	return model
end

FallbackModels.getVfxFolder = getVfxFolder
FallbackModels.cloneLauncherTemplate = cloneLauncherTemplate
FallbackModels.cloneProjectileTemplate = cloneProjectileTemplate

return FallbackModels
