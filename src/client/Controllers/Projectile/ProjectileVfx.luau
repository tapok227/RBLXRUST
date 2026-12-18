--!strict
-- Визуал полёта снарядов, звуки и эффекты взрыва.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local Projectiles = require(ReplicatedStorage.Shared.configs.Projectiles)
local Ammo = require(ReplicatedStorage.Shared.configs.Ammo)
local BulletMath = require(ReplicatedStorage.Shared.BulletMath)
local Ballistics = require(ReplicatedStorage.Shared.Ballistics)
local State = require(script.Parent.ProjectileState)
local FallbackModels = require(script.Parent.FallbackModels)

type ActiveVisualProjectile = {
	SimId: string,
	ServerId: string?,
	Model: Model,
	CreatedAt: number,
	CleanedUp: boolean,
}

local EXPLOSION_SOUND_ID = State.EXPLOSION_SOUND_ID
local TRAIL_FADE_DELAY = State.TRAIL_FADE_DELAY
local ARROW_STICK_DURATION = State.ARROW_STICK_DURATION
local activeVisualsBySimId = State.activeVisualsBySimId
local activeVisualsByServerId = State.activeVisualsByServerId
local pendingLocalQueue = State.pendingLocalQueue
local getVfxFolder = FallbackModels.getVfxFolder
local cloneProjectileTemplate = FallbackModels.cloneProjectileTemplate

local ProjectileVfx = {}

local function playSoundAtPosition(
	position: Vector3,
	playbackSpeed: number,
	volume: number,
	maxDist: number,
	soundIdOverride: string?
)
	local anchor = Instance.new("Part")
	anchor.Name = "ProjectileSoundAnchor"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Position = position
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Parent = getVfxFolder()

	local sound = Instance.new("Sound")
	sound.SoundId = soundIdOverride or EXPLOSION_SOUND_ID
	sound.Volume = volume
	sound.PlaybackSpeed = playbackSpeed
	sound.RollOffMaxDistance = maxDist
	sound.Parent = anchor
	sound:Play()

	sound.Ended:Once(function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)

	task.delay(4.0, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

local function cleanupVisualRecord(record: ActiveVisualProjectile)
	if record.CleanedUp then
		return
	end
	record.CleanedUp = true
	activeVisualsBySimId[record.SimId] = nil
	if record.ServerId ~= nil and activeVisualsByServerId[record.ServerId] == record then
		activeVisualsByServerId[record.ServerId] = nil
	end
	if record.Model.Parent then
		record.Model:Destroy()
	end
end

local function hideVisualBodyAndFadeTrail(record: ActiveVisualProjectile)
	if record.CleanedUp then
		return
	end
	for _, desc in record.Model:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Transparency = 1
		elseif desc:IsA("ParticleEmitter") then
			desc.Enabled = false
		end
	end
	task.delay(TRAIL_FADE_DELAY, function()
		cleanupVisualRecord(record)
	end)
end

local function freezeArrowAndCleanup(record: ActiveVisualProjectile)
	if record.CleanedUp then
		return
	end
	for _, desc in record.Model:GetDescendants() do
		if desc:IsA("Trail") or desc:IsA("ParticleEmitter") then
			desc.Enabled = false
		end
	end
	task.delay(ARROW_STICK_DURATION, function()
		if record.CleanedUp then
			return
		end
		for _, desc in record.Model:GetDescendants() do
			if desc:IsA("BasePart") and desc.Name ~= "Body" then
				TweenService:Create(
					desc,
					TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ Transparency = 1 }
				):Play()
			end
		end
		task.delay(0.38, function()
			cleanupVisualRecord(record)
		end)
	end)
end

local function isCharacterHitInstance(inst: Instance): boolean
	local current: Instance? = inst
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") and current:FindFirstChildOfClass("Humanoid") ~= nil then
			return true
		end
		current = current.Parent
	end
	return false
end

local function spawnVisualBallistic(
	serverId: string?,
	projectileConfigId: string,
	origin: Vector3,
	initialVelocity: Vector3,
	gravity: number,
	maxLifetime: number,
	excludeInstances: { Instance },
	drag: number?
): ActiveVisualProjectile
	State.nextLocalSimSeq += 1
	local simId = string.format("vis_proj_%d", State.nextLocalSimSeq)

	local projModel = cloneProjectileTemplate(projectileConfigId)
	projModel.Name = if serverId ~= nil then serverId else simId
	projModel:PivotTo(Ballistics.ComputeCFrame(origin, initialVelocity))
	projModel.Parent = getVfxFolder()

	local record: ActiveVisualProjectile = {
		SimId = simId,
		ServerId = serverId,
		Model = projModel,
		CreatedAt = os.clock(),
		CleanedUp = false,
	}

	activeVisualsBySimId[simId] = record
	if serverId ~= nil then
		activeVisualsByServerId[serverId] = record
	end

	Ballistics.Spawn({
		Id = simId,
		Origin = origin,
		InitialVelocity = initialVelocity,
		Gravity = gravity,
		Drag = drag,
		MaxLifetime = maxLifetime,
		ExcludeInstances = excludeInstances,
		OnStep = function(pos: Vector3, vel: Vector3)
			if not record.CleanedUp and record.Model.Parent then
				record.Model:PivotTo(Ballistics.ComputeCFrame(pos, vel))
			end
		end,
		OnHit = function(hitResult: RaycastResult, vel: Vector3)
			if not record.CleanedUp and record.Model.Parent then
				record.Model:PivotTo(Ballistics.ComputeCFrame(hitResult.Position, vel))
				if projectileConfigId == "arrow" and not isCharacterHitInstance(hitResult.Instance) then
					freezeArrowAndCleanup(record)
				else
					hideVisualBodyAndFadeTrail(record)
				end
			end
		end,
		OnExpire = function()
			hideVisualBodyAndFadeTrail(record)
		end,
	})

	return record
end

local function onProjectileSpawn(
	projectileIdAny: any,
	shooterAny: any,
	projectileConfigIdAny: any,
	originAny: any,
	velocityAny: any,
	gravityAny: any,
	dragAny: any
)
	if
		typeof(projectileIdAny) ~= "string"
		or typeof(projectileConfigIdAny) ~= "string"
		or typeof(originAny) ~= "Vector3"
		or typeof(velocityAny) ~= "Vector3"
		or typeof(gravityAny) ~= "number"
	then
		return
	end

	local projectileId = projectileIdAny :: string
	local origin = originAny :: Vector3
	local velocity = velocityAny :: Vector3
	local gravity = gravityAny :: number

	if shooterAny == Players.LocalPlayer then
		local now = os.clock()
		while #pendingLocalQueue > 0 do
			local pending = table.remove(pendingLocalQueue, 1)
			if pending ~= nil and (now - pending.CreatedAt) <= 2.0 then
				if not pending.CleanedUp then
					pending.ServerId = projectileId
					activeVisualsByServerId[projectileId] = pending
				end
				return
			end
		end
	end

	local projCfg = Projectiles[projectileConfigIdAny]
	local ammo = Ammo[projectileConfigIdAny]
	local maxLifetime = if projCfg
		then math.min(projCfg.MaxLifetime, Types.MAX_PROJECTILE_LIFETIME)
		elseif ammo ~= nil then BulletMath.AmmoLifetime(ammo)
		else Types.MAX_PROJECTILE_LIFETIME
	local drag = if typeof(dragAny) == "number"
			and dragAny == dragAny
			and dragAny >= 0
			and dragAny < 100
		then dragAny :: number
		else 0

	local excludes: { Instance } = { getVfxFolder() }
	if typeof(shooterAny) == "Instance" and shooterAny:IsA("Player") and shooterAny.Character ~= nil then
		table.insert(excludes, shooterAny.Character)
	end

	spawnVisualBallistic(projectileId, projectileConfigIdAny, origin, velocity, gravity, maxLifetime, excludes, drag)
	if projCfg ~= nil and projectileConfigIdAny ~= "arrow" then
		playSoundAtPosition(origin, 1.85, 0.55, 180, nil)
	end
end

local function onExplosionEffect(originAny: any, radiusAny: any, sourceIdAny: any, projectileIdAny: any)
	if typeof(originAny) ~= "Vector3" or typeof(radiusAny) ~= "number" then
		return
	end

	local origin = originAny :: Vector3
	local radius = math.clamp(radiusAny :: number, 1, 60)

	if typeof(projectileIdAny) == "string" then
		local record = activeVisualsByServerId[projectileIdAny]
		if record ~= nil then
			Ballistics.Cancel(record.SimId)
			hideVisualBodyAndFadeTrail(record)
		end
	end

	local folder = getVfxFolder()

	if sourceIdAny == "emp_grenade" then
		local pulseSphere = Instance.new("Part")
		pulseSphere.Name = "EmpPulseSphere"
		pulseSphere.Shape = Enum.PartType.Ball
		pulseSphere.Size = Vector3.new(2, 2, 2)
		pulseSphere.Position = origin
		pulseSphere.Material = Enum.Material.Neon
		pulseSphere.Color = Color3.fromRGB(65, 200, 255)
		pulseSphere.Transparency = 0.25
		pulseSphere.Anchored = true
		pulseSphere.CanCollide = false
		pulseSphere.CanQuery = false
		pulseSphere.CanTouch = false
		pulseSphere.CastShadow = false
		pulseSphere.Parent = folder

		local empTween = TweenService:Create(
			pulseSphere,
			TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = Vector3.new(radius * 2, radius * 2, radius * 2), Transparency = 1 }
		)
		empTween:Play()
		task.delay(0.48, function()
			if pulseSphere.Parent then
				pulseSphere:Destroy()
			end
		end)
		playSoundAtPosition(origin, 2.2, 0.9, 240, nil)
		return
	elseif sourceIdAny == "smoke_grenade" then
		local puff = Instance.new("Part")
		puff.Name = "SmokeBurstVisual"
		puff.Shape = Enum.PartType.Ball
		puff.Size = Vector3.new(3, 3, 3)
		puff.Position = origin + Vector3.new(0, 1.5, 0)
		puff.Material = Enum.Material.SmoothPlastic
		puff.Color = Color3.fromRGB(195, 202, 210)
		puff.Transparency = 0.35
		puff.Anchored = true
		puff.CanCollide = false
		puff.CanQuery = false
		puff.CanTouch = false
		puff.CastShadow = false
		puff.Parent = folder

		local smokeTween = TweenService:Create(
			puff,
			TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = Vector3.new(radius * 1.4, radius * 1.0, radius * 1.4), Transparency = 1 }
		)
		smokeTween:Play()
		task.delay(0.58, function()
			if puff.Parent then
				puff:Destroy()
			end
		end)
		playSoundAtPosition(origin, 0.75, 0.75, 200, "rbxasset://sounds/action_falling.ogg")
		return
	end

	local explosion = Instance.new("Explosion")
	explosion.Position = origin
	explosion.BlastRadius = radius
	explosion.BlastPressure = 0
	explosion.DestroyJointRadiusPercent = 0
	explosion.ExplosionType = Enum.ExplosionType.NoCraters
	explosion.Parent = folder

	local fireball = Instance.new("Part")
	fireball.Name = "ExplosionFireball"
	fireball.Shape = Enum.PartType.Ball
	fireball.Size = Vector3.new(2, 2, 2)
	fireball.Position = origin
	fireball.Material = Enum.Material.Neon
	fireball.Color = Color3.fromRGB(255, 140, 45)
	fireball.Transparency = 0.15
	fireball.Anchored = true
	fireball.CanCollide = false
	fireball.CanQuery = false
	fireball.CanTouch = false
	fireball.CastShadow = false
	fireball.Parent = folder

	local targetSize = Vector3.new(radius * 1.1, radius * 1.1, radius * 1.1)
	local tween = TweenService:Create(
		fireball,
		TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = targetSize, Transparency = 1 }
	)
	tween:Play()

	task.delay(0.38, function()
		if fireball.Parent then
			fireball:Destroy()
		end
	end)

	task.delay(2.0, function()
		if explosion.Parent then
			explosion:Destroy()
		end
	end)

	playSoundAtPosition(origin, 1.0, 1.0, 320, nil)
end

ProjectileVfx.playSoundAtPosition = playSoundAtPosition
ProjectileVfx.spawnVisualBallistic = spawnVisualBallistic
ProjectileVfx.onProjectileSpawn = onProjectileSpawn
ProjectileVfx.onExplosionEffect = onExplosionEffect

return ProjectileVfx
