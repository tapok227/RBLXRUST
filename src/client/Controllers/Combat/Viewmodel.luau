--!strict
-- Viewmodel (COMBAT_PLAN, Фаза 3): модель оружия перед камерой в 1-м лице — от бедра / ADS (мушка в центре),
-- инерция за мышью, покачивание от шага, позы спринта и перезарядки, откат за выстрел. Без рук (greybox).
-- Позицию считает FirstPerson в своём RenderStep — после отдачи камеры, чтобы оружие шло за ней.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local WeaponFeel = require(ReplicatedStorage.Shared.configs.WeaponFeel)
local WeaponFeelMath = require(ReplicatedStorage.Shared.WeaponFeelMath)
local WeaponModelFactory = require(script.Parent.WeaponModelFactory)

type FeelConfig = WeaponFeel.FeelConfig

export type FrameContext = {
	AdsAlpha: number, -- 0..1, уже сглаженный
	Sprinting: boolean,
	Crouching: boolean,
	Reloading: boolean,
	HorizSpeed: number,
	MouseDelta: Vector2,
}

local G = WeaponFeel.GLOBAL
local lerp = WeaponFeelMath.Lerp
local stepSpring = WeaponFeelMath.StepSpring

local model: Model? = nil
local currentId: string? = nil
local feel: FeelConfig? = nil
local aimPoint = Vector3.zero
local swayPitch, swayPitchVel, swayYaw, swayYawVel = 0, 0, 0, 0
local shotKick = WeaponFeelMath.NewKick() -- X: откат назад (studs), Y: подброс (градусы)
local bobPhase = 0
local sprintAlpha = 0
local reloadAlpha = 0

local Viewmodel = {}

local function resetMotion()
	swayPitch, swayPitchVel, swayYaw, swayYawVel = 0, 0, 0, 0
	WeaponFeelMath.ResetKick(shotKick)
	sprintAlpha, reloadAlpha = 0, 0
end

function Viewmodel.Clear()
	if model ~= nil then
		model:Destroy()
	end
	model, currentId, feel = nil, nil, nil
	resetMotion()
end

-- weaponId = nil или оружие без записи WeaponFeel — viewmodel убирается.
function Viewmodel.Set(weaponId: string?, camera: Camera)
	if weaponId == currentId and model ~= nil and model.Parent == camera then
		return
	end
	Viewmodel.Clear()
	local nextFeel = if weaponId ~= nil then WeaponFeel.Get(weaponId) else nil
	local nextModel = if weaponId ~= nil and nextFeel ~= nil then WeaponModelFactory.Clone(weaponId) else nil
	if nextModel == nil then
		return
	end
	for _, desc in nextModel:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CastShadow = false
		end
	end
	aimPoint = WeaponModelFactory.GetPoint(nextModel, "AimPoint")
	nextModel.Name = "WeaponViewmodel"
	nextModel.Parent = camera
	model, currentId, feel = nextModel, weaponId, nextFeel
end

function Viewmodel.GetModel(): Model?
	return model
end

function Viewmodel.GetMuzzle(): Attachment?
	return if model ~= nil then WeaponModelFactory.GetMuzzle(model) else nil
end

function Viewmodel.Kick()
	if feel == nil then
		return
	end
	WeaponFeelMath.AddKick(shotKick, feel.KickBack, feel.KickUpDeg, feel.KickBack * 3, feel.KickUpDeg * 3)
end

local function approach(value: number, target: number, speed: number, dt: number): number
	return value + (target - value) * math.min(1, speed * dt)
end

local function pose(degrees: Vector3, alpha: number): CFrame
	return CFrame.Angles(math.rad(degrees.X * alpha), math.rad(degrees.Y * alpha), math.rad(degrees.Z * alpha))
end

function Viewmodel.Update(dt: number, cameraCFrame: CFrame, ctx: FrameContext)
	local cfg = feel
	if model == nil or cfg == nil then
		return
	end
	local ads = ctx.AdsAlpha

	local swayScale = lerp(1, G.AdsSwayMultiplier, ads)
	local targetPitch, targetYaw =
		WeaponFeelMath.SwayTarget(ctx.MouseDelta.X, ctx.MouseDelta.Y, cfg.SwayPerPixelDeg * swayScale, cfg.SwayMaxDeg)
	swayPitch, swayPitchVel = stepSpring(swayPitch, swayPitchVel, targetPitch, G.SwayStiffness, dt)
	swayYaw, swayYawVel = stepSpring(swayYaw, swayYawVel, targetYaw, G.SwayStiffness, dt)

	WeaponFeelMath.StepKick(shotKick, G.KickRecoveryRate, G.KickStiffness, dt)

	local bobScale = (if ctx.Sprinting then G.SprintBobMultiplier else 1)
		* (if ctx.Crouching then G.CrouchBobMultiplier else 1)
		* lerp(1, G.AdsBobMultiplier, ads)
	bobPhase = WeaponFeelMath.BobPhase(bobPhase, ctx.HorizSpeed, G.BobFrequency, dt)
	local amplitude = WeaponFeelMath.BobAmplitude(cfg.BobAmount, ctx.HorizSpeed, Config.BASE_WALK_SPEED, bobScale)
	local bobX, bobY = WeaponFeelMath.BobOffset(bobPhase, amplitude)

	sprintAlpha = approach(sprintAlpha, if ctx.Sprinting then 1 else 0, G.PoseSpeed, dt)
	reloadAlpha = approach(reloadAlpha, if ctx.Reloading then 1 else 0, G.PoseSpeed, dt)

	local base = cfg.HipOffset:Lerp(WeaponFeelMath.AdsOffset(aimPoint, cfg.AdsSightDistance), ads)
	local offset = base
		+ Vector3.new(bobX, bobY, shotKick.X)
		+ G.SprintPoseOffset * sprintAlpha
		+ G.ReloadPoseOffset * reloadAlpha
	local rotation = CFrame.Angles(math.rad(swayPitch + shotKick.Y), math.rad(swayYaw), math.rad(swayYaw * 0.5))
	model:PivotTo(
		cameraCFrame
			* CFrame.new(offset)
			* rotation
			* pose(cfg.HipRotationDeg, 1 - ads)
			* pose(G.SprintPoseDeg, sprintAlpha)
			* pose(G.ReloadPoseDeg, reloadAlpha)
	)
end

return Viewmodel
