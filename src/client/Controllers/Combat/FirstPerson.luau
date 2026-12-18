--!strict
-- Камера боя (COMBAT_PLAN, Фаза 3, решения №1–2): с оружием из configs/WeaponFeel — принудительное 1-е лицо,
-- viewmodel, ADS на ПКМ (FOV, чувствительность, замедление шага через сервер — AimStateRequest), отдача камеры
-- с возвратом (паттерн + шум), дрожь при уроне, слабый head bob, без курсора/крестика.
-- Один RenderStep после камеры Roblox: поворот отдачи пишется дельтой (CameraModule берёт взгляд из camera.CFrame),
-- смещение head bob — абсолютно (позицию модуль строит заново каждый кадр).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local WeaponFeel = require(ReplicatedStorage.Shared.configs.WeaponFeel)
local WeaponFeelMath = require(ReplicatedStorage.Shared.WeaponFeelMath)
local WeaponState = require(script.Parent.WeaponState)
local Viewmodel = require(script.Parent.Viewmodel)
local ShotFx = require(script.Parent.ShotFx)

type WeaponConfig = Types.WeaponConfig

export type Deps = {
	GetEquipped: () -> (string, WeaponConfig),
	IsUiOpen: () -> boolean,
}

local G = WeaponFeel.GLOBAL
local lerp = WeaponFeelMath.Lerp
local RENDER_STEP_NAME = "CombatFirstPerson"
local REFERENCE_DT = 1 / 60

local deps: Deps? = nil
local weaponView = false
local savedZoom = 12
local aimHeld = false
local devAim = false
local aiming = false
local adsAlpha = 0
local recoil = WeaponFeelMath.NewKick() -- X: pitch, Y: yaw (градусы)
local flinch = WeaponFeelMath.NewKick()
local appliedPitch, appliedYaw = 0, 0
local recoilRecoveryRate = 6
local shotIndex = 0
local lastShotAt = -math.huge
local headBobPhase = 0
local lastHealth = 0
local healthConn: RBXScriptConnection? = nil
local rng = Random.new()
local isInitialized = false

local FirstPerson = {}

local function getHumanoid(): (Humanoid?, BasePart?)
	local player = Players.LocalPlayer
	local character = if player ~= nil then player.Character else nil
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil, nil
	end
	return humanoid, root
end

local function setAiming(value: boolean)
	if value == aiming then
		return
	end
	aiming = value
	Net.GetEvent(Net.Events.AimStateRequest):FireServer(value)
end

local function resetCameraEffects()
	WeaponFeelMath.ResetKick(recoil)
	WeaponFeelMath.ResetKick(flinch)
	appliedPitch, appliedYaw = 0, 0
	adsAlpha = 0
end

local function setWeaponView(enabled: boolean, camera: Camera)
	if enabled == weaponView then
		return
	end
	weaponView = enabled
	local player = Players.LocalPlayer
	if player == nil then
		return
	end
	if enabled then
		savedZoom = math.max((camera.CFrame.Position - camera.Focus.Position).Magnitude, 8)
		player.CameraMode = Enum.CameraMode.LockFirstPerson
		return
	end
	setAiming(false)
	resetCameraEffects()
	Viewmodel.Clear()
	player.CameraMode = Enum.CameraMode.Classic
	camera.FieldOfView = G.HipFov
	UserInputService.MouseDeltaSensitivity = 1
	UserInputService.MouseIconEnabled = true
	-- Classic остаётся на зуме 1-го лица: на кадр поднимаем минимум зума, чтобы камера отъехала назад.
	local previousMin = player.CameraMinZoomDistance
	player.CameraMinZoomDistance = math.clamp(savedZoom, previousMin, player.CameraMaxZoomDistance)
	task.delay(0.1, function()
		player.CameraMinZoomDistance = previousMin
	end)
end

local function applyCameraOffsets(camera: Camera, dt: number, ads: number, speed: number, sprinting: boolean): CFrame
	local rate = WeaponFeelMath.RecoveryRate(
		recoilRecoveryRate,
		os.clock() - lastShotAt,
		G.RecoilRecoveryDelay,
		G.FiringRecoveryFactor
	)
	WeaponFeelMath.StepKick(recoil, rate, G.RecoilFollowStiffness, dt)
	WeaponFeelMath.StepKick(flinch, G.FlinchRecoveryRate, G.RecoilFollowStiffness, dt)

	local totalPitch, totalYaw = recoil.X + flinch.X, recoil.Y + flinch.Y
	local deltaPitch, deltaYaw = totalPitch - appliedPitch, totalYaw - appliedYaw
	appliedPitch, appliedYaw = totalPitch, totalYaw

	local cf = camera.CFrame
	if deltaPitch ~= 0 or deltaYaw ~= 0 then
		-- yaw вокруг мировой вертикали (без крена), pitch вокруг своей оси X.
		local position = cf.Position
		cf = CFrame.new(position)
			* CFrame.Angles(0, math.rad(deltaYaw), 0)
			* (cf - position)
			* CFrame.Angles(math.rad(deltaPitch), 0, 0)
	end

	headBobPhase = WeaponFeelMath.BobPhase(headBobPhase, speed, G.BobFrequency, dt)
	local bobScale = (if sprinting then G.SprintBobMultiplier else 1) * lerp(1, G.AdsBobMultiplier, ads)
	local amplitude = WeaponFeelMath.BobAmplitude(G.HeadBobAmount, speed, Config.BASE_WALK_SPEED, bobScale)
	local bobX, bobY = WeaponFeelMath.BobOffset(headBobPhase, amplitude)
	cf *= CFrame.new(bobX * 0.5, bobY, 0)
	camera.CFrame = cf
	return cf
end

local function onRenderStep(dt: number)
	local camera = Workspace.CurrentCamera
	local d = deps
	if camera == nil or d == nil then
		return
	end
	local weaponId, weapon = d.GetEquipped()
	local feel = WeaponFeel.Get(weaponId)
	local humanoid, root = getHumanoid()
	setWeaponView(feel ~= nil and humanoid ~= nil, camera)
	if not weaponView or feel == nil or root == nil then
		return
	end
	recoilRecoveryRate = weapon.RecoilRecoveryRate or recoilRecoveryRate

	local uiOpen = d.IsUiOpen()
	if uiOpen then
		-- Инвентарь/крафт в 1-м лице: свободный курсор (CameraModule снова зажмёт его, когда UI закроют).
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
	UserInputService.MouseIconEnabled = uiOpen

	local player = Players.LocalPlayer
	local sprinting = player ~= nil and player:GetAttribute("IsSprinting") == true
	local reloading = WeaponState.IsReloading()
	setAiming((aimHeld or devAim) and not uiOpen and not sprinting and not reloading)

	adsAlpha = WeaponFeelMath.StepAds(adsAlpha, aiming, feel.AdsTime, dt)
	local ads = WeaponFeelMath.SmoothStep(adsAlpha)
	camera.FieldOfView = lerp(G.HipFov, feel.AdsFov, ads)
	UserInputService.MouseDeltaSensitivity = lerp(1, feel.AdsSensitivity, ads)

	local velocity = root.AssemblyLinearVelocity
	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local cameraCFrame = applyCameraOffsets(camera, dt, ads, speed, sprinting)

	Viewmodel.Set(weaponId, camera)
	-- Дельта мыши за кадр приведена к 60 FPS, чтобы инерция не зависела от частоты кадров.
	local mouseDelta = if uiOpen
		then Vector2.zero
		else UserInputService:GetMouseDelta() * (REFERENCE_DT / math.max(dt, 1 / 240))
	Viewmodel.Update(dt, cameraCFrame, {
		AdsAlpha = ads,
		Sprinting = sprinting,
		Crouching = WeaponState.IsCrouching(),
		Reloading = reloading,
		HorizSpeed = speed,
		MouseDelta = mouseDelta,
	})
end

local function bindHumanoid(character: Model)
	if healthConn ~= nil then
		healthConn:Disconnect()
		healthConn = nil
	end
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid == nil or not humanoid:IsA("Humanoid") then
		return
	end
	lastHealth = humanoid.Health
	healthConn = humanoid.HealthChanged:Connect(function(health: number)
		local damage = lastHealth - health
		lastHealth = health
		local degrees = WeaponFeelMath.FlinchDeg(damage, G.FlinchDegPerDamage, G.FlinchMaxDeg)
		if degrees > 0 and weaponView then
			local pitch = degrees * rng:NextNumber(0.6, 1)
			local yaw = degrees * rng:NextNumber(-0.6, 0.6)
			WeaponFeelMath.AddKick(flinch, pitch, yaw, G.FlinchMaxDeg, G.FlinchMaxDeg)
		end
	end)
end

function FirstPerson.IsWeaponView(): boolean
	return weaponView
end

-- 0..1 (сглажено): для разброса CombatController.
function FirstPerson.GetAdsAlpha(): number
	return WeaponFeelMath.SmoothStep(adsAlpha)
end

-- Свой выстрел (уже отправлен на сервер): отдача камеры, откат viewmodel, вспышка и звук.
function FirstPerson.OnLocalShot(weaponId: string, weapon: WeaponConfig)
	local feel = WeaponFeel.Get(weaponId)
	if not weaponView or feel == nil then
		return
	end
	local now = os.clock()
	shotIndex = WeaponFeelMath.NextShotIndex(shotIndex, lastShotAt, now, G.ShotIndexResetTime)
	lastShotAt = now
	local pitchDeg = weapon.RecoilPitchDeg
	if pitchDeg ~= nil and pitchDeg > 0 then
		local pitch, yaw = WeaponFeelMath.RecoilImpulse(
			pitchDeg,
			weapon.RecoilYawPattern,
			shotIndex,
			feel.RecoilNoiseDeg,
			rng:NextNumber(-1, 1),
			rng:NextNumber(-1, 1)
		)
		WeaponFeelMath.AddKick(
			recoil,
			pitch * G.RecoilScale,
			yaw * G.RecoilScale,
			feel.RecoilMaxPitchDeg,
			feel.RecoilMaxYawDeg
		)
	end
	Viewmodel.Kick()
	ShotFx.LocalShot(weaponId, Viewmodel.GetModel(), Viewmodel.GetMuzzle())
end

-- Только Studio (FeelDevHook): ADS без мыши и снимок состояния.
function FirstPerson.SetDevAim(enabled: boolean)
	devAim = enabled
end

function FirstPerson.DevReport(): { [string]: any }
	local camera = Workspace.CurrentCamera
	local player = Players.LocalPlayer
	local model = Viewmodel.GetModel()
	local look = if camera ~= nil then camera.CFrame.LookVector else Vector3.zAxis
	return {
		WeaponView = weaponView,
		CameraMode = if player ~= nil then player.CameraMode.Name else "?",
		Fov = if camera ~= nil then math.floor(camera.FieldOfView * 10 + 0.5) / 10 else 0,
		Aiming = aiming,
		AdsAlpha = math.floor(adsAlpha * 100 + 0.5) / 100,
		RecoilPitchDeg = math.floor(recoil.X * 100 + 0.5) / 100,
		FlinchPitchDeg = math.floor(flinch.X * 100 + 0.5) / 100,
		FlinchTargetDeg = math.floor(flinch.TargetX * 100 + 0.5) / 100,
		CameraPitchDeg = math.floor(math.deg(math.asin(math.clamp(look.Y, -1, 1))) * 100 + 0.5) / 100,
		Viewmodel = if model ~= nil and model.Parent == camera then model.Name else nil,
		ViewmodelParts = if model ~= nil then #model:GetChildren() else 0,
		Muzzle = Viewmodel.GetMuzzle() ~= nil,
		MouseIconEnabled = UserInputService.MouseIconEnabled,
	}
end

function FirstPerson.Init(initDeps: Deps)
	if isInitialized then
		return
	end
	isInitialized = true
	deps = initDeps
	ShotFx.Init()

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if input.UserInputType == Enum.UserInputType.MouseButton2 and not gameProcessedEvent then
			aimHeld = true
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			aimHeld = false
		end
	end)

	local player = Players.LocalPlayer
	if player ~= nil then
		player.CharacterAdded:Connect(function(character: Model)
			-- Новое тело: сервер уже сбросил ADS (ResetSprintState); клиент начинает с бедра.
			aiming = false
			resetCameraEffects()
			bindHumanoid(character)
		end)
		if player.Character ~= nil then
			task.spawn(bindHumanoid, player.Character)
		end
	end

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value + 1, onRenderStep)
end

return FirstPerson
