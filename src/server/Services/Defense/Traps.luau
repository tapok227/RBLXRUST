--!strict
-- Тики ловушек: шипы, мина, дробовик-ловушка.
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local DefenseState = require(ServerScriptService.Server.Services.Defense.DefenseState)
local DefenseTargeting = require(ServerScriptService.Server.Services.Defense.DefenseTargeting)

type ActiveDefenseRecord = DefenseState.ActiveDefenseRecord

local MAX_LOS_PASSES = DefenseState.MAX_LOS_PASSES
local raidHooks = DefenseState.RaidHooks
local getDefenseOriginPosition = DefenseState.GetDefenseOriginPosition
local countStorageAmmo = DefenseState.CountStorageAmmo
local consumeStorageAmmo = DefenseState.ConsumeStorageAmmo
local syncDefenseUiForOwner = DefenseState.SyncDefenseUiForOwner
local broadcastDefenseEffect = DefenseTargeting.BroadcastDefenseEffect
local findCharacterModelFromPart = DefenseTargeting.FindCharacterModelFromPart
local canDefenseHitPlayer = DefenseTargeting.CanDefenseHitPlayer
local collectCandidateTargets = DefenseTargeting.CollectCandidateTargets
local hasLineOfSight = DefenseTargeting.HasLineOfSight
local isCharacterInvulnerable = DefenseTargeting.IsCharacterInvulnerable
local applyDamageToTarget = DefenseTargeting.ApplyDamageToTarget
local applySlowToHumanoid = DefenseTargeting.ApplySlowToHumanoid

local function tickFloorSpikes(record: ActiveDefenseRecord, now: number)
	local cfg = record.Config
	if (now - record.LastFireTime) < cfg.Cooldown then
		return
	end

	local trapPos = getDefenseOriginPosition(record)
	local hitAny = false
	local hitPositions: { Vector3 } = {}

	for _, target in collectCandidateTargets(record) do
		local tPos = target.Root.Position
		local dx = tPos.X - trapPos.X
		local dz = tPos.Z - trapPos.Z
		local horizDist = math.sqrt(dx * dx + dz * dz)
		if
			horizDist <= cfg.Range
			and math.abs(tPos.Y - trapPos.Y) <= 4.0
			and not isCharacterInvulnerable(target.Model)
			and hasLineOfSight(trapPos + Vector3.new(0, 0.6, 0), target.Root, target.Model, record.Model)
		then
			hitAny = true
			table.insert(hitPositions, tPos)
			applyDamageToTarget(record, target.Model, target.Humanoid, cfg.Damage)
			applySlowToHumanoid(target.Humanoid, cfg.SlowMultiplier or 0.55, cfg.SlowDuration or 1.5)
		end
	end

	if hitAny then
		record.LastFireTime = now
		broadcastDefenseEffect("Spikes", trapPos, hitPositions)
		local selfDmg = cfg.SelfDamageOnTrigger or 10
		if record.OnSelfDamage ~= nil then
			record.OnSelfDamage(record.Uid, selfDmg)
		end
	end
end

local function tickLandmine(record: ActiveDefenseRecord)
	if record.Triggered then
		return
	end
	local cfg = record.Config
	local minePos = getDefenseOriginPosition(record)

	for _, target in collectCandidateTargets(record) do
		local tPos = target.Root.Position
		local dx = tPos.X - minePos.X
		local dz = tPos.Z - minePos.Z
		local horizDist = math.sqrt(dx * dx + dz * dz)
		if
			horizDist <= cfg.Range
			and math.abs(tPos.Y - minePos.Y) <= 4.0
			and not isCharacterInvulnerable(target.Model)
			and hasLineOfSight(minePos + Vector3.new(0, 0.6, 0), target.Root, target.Model, record.Model)
		then
			record.Triggered = true
			broadcastDefenseEffect("MineArm", minePos, { tPos })
			task.delay(0.15, function()
				if record.Model.Parent == nil then
					return
				end
				raidHooks.TriggerExplosion({
					Origin = minePos + Vector3.new(0, 0.8, 0),
					Radius = cfg.ExplosionRadius or 14,
					StructureDamage = cfg.ExplosionStructureDamage or 90,
					PlayerDamage = cfg.ExplosionPlayerDamage or 85,
					SourceId = "landmine",
					ExcludeInstances = { record.Model },
				})
				if record.OnSelfDestroy ~= nil then
					record.OnSelfDestroy(record.Uid)
				end
			end)
			break
		end
	end
end

local function castShotgunPellet(
	origin: Vector3,
	dir: Vector3,
	range: number,
	defenseModel: Model
): (RaycastResult?, Vector3)
	local excludeList: { Instance } = { defenseModel }
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeList

	for _ = 1, MAX_LOS_PASSES do
		local hit = Workspace:Raycast(origin, dir * range, params)
		if hit == nil then
			return nil, origin + dir * range
		end
		local charModel = findCharacterModelFromPart(hit.Instance)
		if charModel ~= nil then
			return hit, hit.Position
		end
		if hit.Instance.CanCollide == false and not hit.Instance:IsA("Terrain") then
			table.insert(excludeList, hit.Instance)
			params.FilterDescendantsInstances = excludeList
		else
			return hit, hit.Position
		end
	end
	return nil, origin + dir * range
end

local function tickShotgunTrap(record: ActiveDefenseRecord, now: number)
	local cfg = record.Config
	if (now - record.LastFireTime) < cfg.Cooldown then
		return
	end
	if countStorageAmmo(record) < 1 then
		return
	end

	local muzzlePart = record.Model:FindFirstChild("Muzzle")
	local muzzlePos: Vector3
	local muzzleDir: Vector3
	if muzzlePart and muzzlePart:IsA("BasePart") then
		muzzlePos = muzzlePart.Position
		muzzleDir = muzzlePart.CFrame.LookVector
	else
		muzzlePos = getDefenseOriginPosition(record)
		muzzleDir = record.BaseWorldCF.LookVector
	end

	local maxAngleDeg = cfg.ConeHalfAngleDeg or 35
	local chosenTargetPos: Vector3? = nil
	local chosenTargetModel: Model? = nil
	local chosenTargetRoot: BasePart? = nil
	local bestDist = cfg.Range + 0.01

	for _, target in collectCandidateTargets(record) do
		local targetPos = target.Root.Position
		local toTarget = targetPos - muzzlePos
		local dist = toTarget.Magnitude
		if dist > 0.2 and dist <= cfg.Range and dist < bestDist then
			local unitDir = toTarget / dist
			local angleDeg = math.deg(math.acos(math.clamp(muzzleDir:Dot(unitDir), -1, 1)))
			if angleDeg <= maxAngleDeg and hasLineOfSight(muzzlePos, target.Root, target.Model, record.Model) then
				bestDist = dist
				chosenTargetPos = targetPos
				chosenTargetModel = target.Model
				chosenTargetRoot = target.Root
			end
		end
	end

	if chosenTargetPos == nil or chosenTargetModel == nil or chosenTargetRoot == nil then
		return
	end
	local targetModel = chosenTargetModel :: Model
	local targetRoot = chosenTargetRoot :: BasePart
	if isCharacterInvulnerable(targetModel) or not hasLineOfSight(muzzlePos, targetRoot, targetModel, record.Model) then
		return
	end
	if not consumeStorageAmmo(record, 1) then
		return
	end

	record.LastFireTime = now
	syncDefenseUiForOwner(record)

	local aimDir = ((chosenTargetPos :: Vector3) - muzzlePos).Unit
	local baseAimCF = CFrame.lookAt(muzzlePos, muzzlePos + aimDir)
	local spreadRad = math.rad(cfg.SpreadDeg or 10)
	local pellets = cfg.PelletCount or 6

	local damageByModel: { [Model]: { Humanoid: Humanoid, Damage: number } } = {}
	local endPositions: { Vector3 } = {}

	for _ = 1, pellets do
		local rx = (math.random() * 2 - 1) * spreadRad
		local ry = (math.random() * 2 - 1) * spreadRad
		local pelletDir = (baseAimCF * CFrame.Angles(rx, ry, 0)).LookVector
		local hit, endPos = castShotgunPellet(muzzlePos, pelletDir, cfg.Range, record.Model)
		table.insert(endPositions, endPos)
		if hit ~= nil then
			local charModel, humanoid = findCharacterModelFromPart(hit.Instance)
			if charModel ~= nil and humanoid ~= nil and humanoid.Health > 0 then
				local plr = Players:GetPlayerFromCharacter(charModel)
				if canDefenseHitPlayer(record, plr) then
					local entry = damageByModel[charModel]
					if entry == nil then
						damageByModel[charModel] = { Humanoid = humanoid, Damage = cfg.Damage }
					else
						entry.Damage += cfg.Damage
					end
				end
			end
		end
	end

	for charModel, entry in damageByModel do
		applyDamageToTarget(record, charModel, entry.Humanoid, entry.Damage)
	end

	broadcastDefenseEffect("Shotgun", muzzlePos, endPositions)
end

local Traps = {}

Traps.TickFloorSpikes = tickFloorSpikes
Traps.TickLandmine = tickLandmine
Traps.TickShotgunTrap = tickShotgunTrap

return Traps
