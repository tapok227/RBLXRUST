--!strict
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local HitZones = require(ReplicatedStorage.Shared.configs.HitZones)

export type SpawnOptions = {
	Id: string,
	Origin: Vector3,
	InitialVelocity: Vector3,
	Gravity: number,
	Drag: number?,
	MaxLifetime: number,
	ExcludeInstances: { Instance }?,
	BlockOnSmoke: boolean?,
	OnStep: ((position: Vector3, velocity: Vector3, elapsed: number) -> ())?,
	OnHit: ((hitResult: RaycastResult, velocity: Vector3, elapsed: number) -> ())?,
	OnExpire: ((position: Vector3, velocity: Vector3) -> ())?,
}

type ActiveProjectile = {
	Id: string,
	Origin: Vector3,
	InitialVelocity: Vector3,
	GravityVec: Vector3,
	Drag: number,
	BlockOnSmoke: boolean,
	MaxLifetime: number,
	Elapsed: number,
	CurrentPosition: Vector3,
	ExcludeInstances: { Instance },
	OnStep: ((position: Vector3, velocity: Vector3, elapsed: number) -> ())?,
	OnHit: ((hitResult: RaycastResult, velocity: Vector3, elapsed: number) -> ())?,
	OnExpire: ((position: Vector3, velocity: Vector3) -> ())?,
	Active: boolean,
}

local MAX_STEP_DT = 0.1
local MAX_SEGMENT_FILTER_PASSES = 6

local IGNORED_PROP_NAMES: { [string]: boolean } = {
	GunBody = true,
	GunBarrel = true,
	Muzzle = true,
	HpBillboard = true,
}

local HEAD_PART_NAMES: { [string]: boolean } = {
	Head = true,
	Helmet = true,
	Visor = true,
	Snout = true,
	Ear = true,
	Ear_L = true,
	Ear_R = true,
	Eye = true,
	Eye_L = true,
	Eye_R = true,
}

local THORAX_PART_NAMES: { [string]: boolean } = {
	UpperTorso = true,
	Torso = true,
	HumanoidRootPart = true,
	Vest = true,
	Body = true,
	Neck = true,
	Hump = true,
}

local activeProjectiles: { [string]: ActiveProjectile } = {}
local activeCount = 0
local heartbeatConnection: RBXScriptConnection? = nil

local Ballistics = {}

function Ballistics.IsIgnoredCharacterPart(inst: Instance): boolean
	if IGNORED_PROP_NAMES[inst.Name] == true then
		return true
	end
	if inst:FindFirstAncestorOfClass("Accessory") ~= nil then
		return true
	end
	if inst:FindFirstAncestor("EquippedWeaponVisual") ~= nil then
		return true
	end
	return false
end

-- Head / Thorax / Stomach (LowerTorso) / Legs (*Leg*, *Foot*) / Arms (руки и прочие части).
function Ballistics.ClassifyHitZone(hitPart: BasePart): Types.HitZone
	local name = hitPart.Name
	if HEAD_PART_NAMES[name] == true then
		return "Head"
	elseif THORAX_PART_NAMES[name] == true then
		return "Thorax"
	elseif name == "LowerTorso" then
		return "Stomach"
	elseif string.find(name, "Leg", 1, true) ~= nil or string.find(name, "Foot", 1, true) ~= nil then
		return "Legs"
	end
	return "Arms"
end

function Ballistics.GetZoneMultiplier(zone: Types.HitZone, headshotMultiplier: number?): number
	if zone == "Head" then
		return headshotMultiplier or HitZones.DefaultHeadMult
	end
	return HitZones.Multipliers[zone] or 1.0
end

function Ballistics.IsSmokeVolume(inst: Instance): boolean
	if
		inst.Name == "SmokeVolume"
		or inst:GetAttribute("SmokeVolume") == true
		or CollectionService:HasTag(inst, "SmokeVolume")
	then
		return true
	end
	local parent = inst.Parent
	if parent ~= nil then
		if parent:GetAttribute("SmokeVolume") == true or parent.Name == "SmokeVolumes" then
			return true
		end
	end
	return false
end

function Ballistics.ResolveHitZoneMultiplier(hitPart: BasePart, headshotMultiplier: number?): (Types.HitZone, number)
	local zone = Ballistics.ClassifyHitZone(hitPart)
	return zone, Ballistics.GetZoneMultiplier(zone, headshotMultiplier)
end

function Ballistics.ComputeDistanceFalloff(
	distance: number,
	maxRange: number,
	falloffStartRatio: number?,
	minFalloffMultiplier: number?
): number
	if maxRange <= 0 or distance <= 0 then
		return 1.0
	end
	local minMult = math.clamp(minFalloffMultiplier or 1.0, 0.05, 1.0)
	if minMult >= 1.0 then
		return 1.0
	end
	local startDist = maxRange * math.clamp(falloffStartRatio or 0.5, 0.0, 0.99)
	if distance <= startDist then
		return 1.0
	end
	local span = math.max(1e-3, maxRange - startDist)
	local alpha = math.clamp((distance - startDist) / span, 0, 1)
	return 1.0 - (1.0 - minMult) * alpha
end

function Ballistics.ComputeFinalDamage(
	baseDamage: number,
	hitPart: BasePart,
	distance: number,
	maxRange: number,
	headshotMultiplier: number?,
	falloffStartRatio: number?,
	minFalloffMultiplier: number?
): (number, Types.HitZone)
	local zone, zoneMult = Ballistics.ResolveHitZoneMultiplier(hitPart, headshotMultiplier)
	local falloff = Ballistics.ComputeDistanceFalloff(distance, maxRange, falloffStartRatio, minFalloffMultiplier)
	local finalDamage = math.max(1, math.floor(baseDamage * zoneMult * falloff + 0.5))
	return finalDamage, zone
end

local function findCharacterModel(inst: Instance): Model?
	local current: Instance? = inst
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") then
			if current:FindFirstChildOfClass("Humanoid") ~= nil then
				return current
			end
		end
		current = current.Parent
	end
	return nil
end

local function castSegment(
	origin: Vector3,
	delta: Vector3,
	baseExclude: { Instance },
	blockOnSmoke: boolean
): RaycastResult?
	if delta.Magnitude <= 1e-4 then
		return nil
	end

	local excludeCopy: { Instance } = table.clone(baseExclude)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeCopy

	for _ = 1, MAX_SEGMENT_FILTER_PASSES do
		local result = Workspace:Raycast(origin, delta, params)
		if result == nil then
			return nil
		end

		if blockOnSmoke and Ballistics.IsSmokeVolume(result.Instance) then
			return result
		elseif findCharacterModel(result.Instance) ~= nil then
			if Ballistics.IsIgnoredCharacterPart(result.Instance) then
				table.insert(excludeCopy, result.Instance)
				params.FilterDescendantsInstances = excludeCopy
			else
				return result
			end
		elseif result.Instance.CanCollide == false and not result.Instance:IsA("Terrain") then
			table.insert(excludeCopy, result.Instance)
			params.FilterDescendantsInstances = excludeCopy
		else
			return result
		end
	end

	return nil
end

function Ballistics.CastHitscan(
	origin: Vector3,
	unitDir: Vector3,
	range: number,
	baseExclude: { Instance },
	blockOnSmoke: boolean?
): (RaycastResult?, boolean, Vector3)
	local clampedRange = math.max(0.01, range)
	local excludeCopy: { Instance } = table.clone(baseExclude)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeCopy

	local rayDelta = unitDir * clampedRange
	for _ = 1, MAX_SEGMENT_FILTER_PASSES do
		local result = Workspace:Raycast(origin, rayDelta, params)
		if result == nil then
			return nil, false, origin + rayDelta
		end

		if Ballistics.IsSmokeVolume(result.Instance) then
			if blockOnSmoke == true then
				return nil, true, result.Position
			end
			table.insert(excludeCopy, result.Instance)
			params.FilterDescendantsInstances = excludeCopy
			continue
		end

		if findCharacterModel(result.Instance) ~= nil then
			if Ballistics.IsIgnoredCharacterPart(result.Instance) then
				table.insert(excludeCopy, result.Instance)
				params.FilterDescendantsInstances = excludeCopy
			else
				return result, false, result.Position
			end
		elseif result.Instance.CanCollide == false and not result.Instance:IsA("Terrain") then
			table.insert(excludeCopy, result.Instance)
			params.FilterDescendantsInstances = excludeCopy
		else
			return result, false, result.Position
		end
	end

	return nil, false, origin + rayDelta
end

local function disconnectHeartbeatIfEmpty()
	if activeCount <= 0 and heartbeatConnection ~= nil then
		heartbeatConnection:Disconnect()
		heartbeatConnection = nil
	end
end

local function removeProjectile(proj: ActiveProjectile)
	if not proj.Active then
		return
	end
	proj.Active = false
	if activeProjectiles[proj.Id] == proj then
		activeProjectiles[proj.Id] = nil
		activeCount = math.max(0, activeCount - 1)
	end
end

local function onHeartbeat(dt: number)
	if activeCount <= 0 then
		disconnectHeartbeatIfEmpty()
		return
	end

	local stepDt = math.min(math.max(dt, 0), MAX_STEP_DT)
	if stepDt <= 0 then
		return
	end

	local snapshot: { ActiveProjectile } = {}
	for _, proj in activeProjectiles do
		if proj.Active then
			table.insert(snapshot, proj)
		end
	end

	for _, proj in snapshot do
		if not proj.Active then
			continue
		end

		local prevPos = proj.CurrentPosition
		local nextElapsed = math.min(proj.Elapsed + stepDt, proj.MaxLifetime)
		local nextPos =
			Ballistics.ComputePosition(proj.Origin, proj.InitialVelocity, proj.GravityVec, nextElapsed, proj.Drag)
		local nextVel = Ballistics.ComputeVelocity(proj.InitialVelocity, proj.GravityVec, nextElapsed, proj.Drag)

		local segmentDelta = nextPos - prevPos
		local hitResult = castSegment(prevPos, segmentDelta, proj.ExcludeInstances, proj.BlockOnSmoke)

		if hitResult ~= nil then
			removeProjectile(proj)
			if proj.OnHit ~= nil then
				-- Время и скорость в точке попадания (доля отрезка), а не в конце кадра.
				local segLen = segmentDelta.Magnitude
				local frac = if segLen > 1e-6
					then math.clamp((hitResult.Position - prevPos).Magnitude / segLen, 0, 1)
					else 1
				local hitElapsed = proj.Elapsed + (nextElapsed - proj.Elapsed) * frac
				local hitVel = Ballistics.ComputeVelocity(proj.InitialVelocity, proj.GravityVec, hitElapsed, proj.Drag)
				local ok, err = pcall(proj.OnHit, hitResult, hitVel, hitElapsed)
				if not ok then
					warn(string.format("[Ballistics] OnHit callback error (%s): %s", proj.Id, tostring(err)))
				end
			end
		elseif nextElapsed >= proj.MaxLifetime then
			removeProjectile(proj)
			if proj.OnExpire ~= nil then
				local ok, err = pcall(proj.OnExpire, nextPos, nextVel)
				if not ok then
					warn(string.format("[Ballistics] OnExpire callback error (%s): %s", proj.Id, tostring(err)))
				end
			end
		else
			proj.Elapsed = nextElapsed
			proj.CurrentPosition = nextPos
			if proj.OnStep ~= nil then
				local ok, err = pcall(proj.OnStep, nextPos, nextVel, nextElapsed)
				if not ok then
					warn(string.format("[Ballistics] OnStep callback error (%s): %s", proj.Id, tostring(err)))
				end
			end
		end
	end

	disconnectHeartbeatIfEmpty()
end

local function ensureHeartbeatConnected()
	if heartbeatConnection == nil then
		heartbeatConnection = RunService.Heartbeat:Connect(onHeartbeat)
	end
end

-- Линейное сопротивление (drag k, 1/s): dv/dt = g - k*v. При k ~ 0 — обычная парабола.
local MIN_DRAG = 1e-6

function Ballistics.ComputePosition(
	origin: Vector3,
	initialVelocity: Vector3,
	gravity: Vector3,
	elapsed: number,
	drag: number?
): Vector3
	local k = drag or 0
	if k <= MIN_DRAG then
		return origin + initialVelocity * elapsed + gravity * (0.5 * elapsed * elapsed)
	end
	local terminal = gravity / k
	return origin + terminal * elapsed + (initialVelocity - terminal) * ((1 - math.exp(-k * elapsed)) / k)
end

function Ballistics.ComputeVelocity(initialVelocity: Vector3, gravity: Vector3, elapsed: number, drag: number?): Vector3
	local k = drag or 0
	if k <= MIN_DRAG then
		return initialVelocity + gravity * elapsed
	end
	local terminal = gravity / k
	return terminal + (initialVelocity - terminal) * math.exp(-k * elapsed)
end

function Ballistics.ComputeCFrame(position: Vector3, velocity: Vector3): CFrame
	if velocity.Magnitude > 1e-4 then
		return CFrame.lookAt(position, position + velocity)
	end
	return CFrame.new(position)
end

function Ballistics.Spawn(options: SpawnOptions): string
	if activeProjectiles[options.Id] ~= nil then
		removeProjectile(activeProjectiles[options.Id])
	end

	local excludeCopy: { Instance } = {}
	if options.ExcludeInstances ~= nil then
		for _, inst in options.ExcludeInstances do
			table.insert(excludeCopy, inst)
		end
	end

	local proj: ActiveProjectile = {
		Id = options.Id,
		Origin = options.Origin,
		InitialVelocity = options.InitialVelocity,
		GravityVec = Vector3.new(0, -math.max(0, options.Gravity), 0),
		Drag = math.max(0, options.Drag or 0),
		BlockOnSmoke = options.BlockOnSmoke == true,
		MaxLifetime = math.max(0.05, options.MaxLifetime),
		Elapsed = 0,
		CurrentPosition = options.Origin,
		ExcludeInstances = excludeCopy,
		OnStep = options.OnStep,
		OnHit = options.OnHit,
		OnExpire = options.OnExpire,
		Active = true,
	}

	activeProjectiles[options.Id] = proj
	activeCount += 1
	ensureHeartbeatConnected()

	if options.OnStep ~= nil then
		local ok, err = pcall(options.OnStep, options.Origin, options.InitialVelocity, 0)
		if not ok then
			warn(string.format("[Ballistics] Initial OnStep error (%s): %s", options.Id, tostring(err)))
		end
	end

	return options.Id
end

function Ballistics.Cancel(projectileId: string): boolean
	local proj = activeProjectiles[projectileId]
	if proj == nil then
		return false
	end
	removeProjectile(proj)
	disconnectHeartbeatIfEmpty()
	return true
end

function Ballistics.GetActiveCount(): number
	return activeCount
end

return Ballistics
