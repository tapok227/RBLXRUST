--!strict
-- Модели оружия (COMBAT_PLAN, Фаза 3): шаблон из `ReplicatedStorage.Assets.Weapons.<Asset>` или greybox из
-- `configs/WeaponModels`. Одна модель и для руки персонажа (ProjectileController), и для viewmodel (Combat/Viewmodel).
-- В рукояти (`Handle` / PrimaryPart) всегда есть Attachment `Muzzle` (вспышка) и `AimPoint` (мушка для ADS).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponModels = require(ReplicatedStorage.Shared.configs.WeaponModels)
local FallbackModels = require(script.Parent.Parent.Projectile.FallbackModels)

type WeaponModelSpec = WeaponModels.WeaponModelSpec

local LAUNCHER_ID = "rocket_launcher"
-- Ракетница строится в FallbackModels (труба вдоль Z на высоте 0.55, планка прицела слева).
local LAUNCHER_MUZZLE = Vector3.new(0, 0.55, -2.05)
local LAUNCHER_AIM_POINT = Vector3.new(-0.28, 1.06, -0.55)

local CYLINDER_ALONG_Z = CFrame.Angles(0, math.rad(90), 0)
local PART_SHAPES: { [string]: Enum.PartType } = {
	Block = Enum.PartType.Block,
	Cylinder = Enum.PartType.Cylinder,
	Ball = Enum.PartType.Ball,
}

local WeaponModelFactory = {}

local function findTemplate(assetName: string): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local weapons = if assets ~= nil then assets:FindFirstChild("Weapons") else nil
	local template = if weapons ~= nil then weapons:FindFirstChild(assetName) else nil
	return if template ~= nil and template:IsA("Model") then template else nil
end

local function buildFromSpec(spec: WeaponModelSpec): Model
	local model = Instance.new("Model")
	model.Name = spec.Asset
	local handle: BasePart? = nil
	for _, partSpec in spec.Parts do
		local part = Instance.new("Part")
		part.Name = partSpec.Name
		part.Shape = PART_SHAPES[partSpec.Shape] or Enum.PartType.Block
		part.Size = partSpec.Size
		part.CFrame = if partSpec.Shape == "Cylinder"
			then CFrame.new(partSpec.Pos) * CYLINDER_ALONG_Z
			else CFrame.new(partSpec.Pos)
		part.Color = partSpec.Color
		part.Material = partSpec.Material or Enum.Material.Metal
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = model
		if handle == nil then
			handle = part
		else
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = part
			weld.Parent = part
		end
	end
	model.PrimaryPart = handle
	model.WorldPivot = CFrame.new()
	return model
end

local function ensureAttachment(handle: BasePart, name: string, modelPoint: Vector3)
	if handle:FindFirstChild(name) ~= nil then
		return
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.Position = handle.CFrame:PointToObjectSpace(modelPoint)
	attachment.Parent = handle
end

function WeaponModelFactory.HasModel(itemId: string): boolean
	return itemId == LAUNCHER_ID or WeaponModels[itemId] ~= nil
end

-- Новая модель (части не заякорены, без столкновений и запросов; сварены с рукоятью). nil — у предмета нет модели.
function WeaponModelFactory.Clone(itemId: string): Model?
	local spec = WeaponModels[itemId]
	local model: Model
	local muzzle: Vector3
	local aimPoint: Vector3
	if itemId == LAUNCHER_ID then
		model = FallbackModels.cloneLauncherTemplate()
		muzzle, aimPoint = LAUNCHER_MUZZLE, LAUNCHER_AIM_POINT
	elseif spec ~= nil then
		local template = findTemplate(spec.Asset)
		model = if template ~= nil then template:Clone() else buildFromSpec(spec)
		muzzle, aimPoint = spec.Muzzle, spec.AimPoint
	else
		return nil
	end

	local handle = model.PrimaryPart or model:FindFirstChild("Handle")
	if handle == nil or not handle:IsA("BasePart") then
		model:Destroy()
		return nil
	end
	model.PrimaryPart = handle
	-- Шаблон мог быть сохранён не в начале координат: точки конфига отсчитываются от пивота модели.
	local pivot = model:GetPivot()
	ensureAttachment(handle, "Muzzle", pivot:PointToWorldSpace(muzzle))
	ensureAttachment(handle, "AimPoint", pivot:PointToWorldSpace(aimPoint))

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

-- Точка в координатах пивота модели (для ADS/вспышки); Vector3.zero, если Attachment нет.
function WeaponModelFactory.GetPoint(model: Model, attachmentName: string): Vector3
	local handle = model.PrimaryPart
	local attachment = if handle ~= nil then handle:FindFirstChild(attachmentName) else nil
	if attachment == nil or not attachment:IsA("Attachment") then
		return Vector3.zero
	end
	local point: Vector3 = model:GetPivot():PointToObjectSpace(attachment.WorldPosition)
	return point
end

function WeaponModelFactory.GetMuzzle(model: Model): Attachment?
	local handle = model.PrimaryPart
	local attachment = if handle ~= nil then handle:FindFirstChild("Muzzle") else nil
	return if attachment ~= nil and attachment:IsA("Attachment") then attachment else nil
end

return WeaponModelFactory
