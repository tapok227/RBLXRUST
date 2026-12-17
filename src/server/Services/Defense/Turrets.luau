--!strict
-- Тики автотурели, HBHF-сенсора и умной двери.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Ballistics = require(ReplicatedStorage.Shared.Ballistics)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local DefenseState = require(ServerScriptService.Server.Services.Defense.DefenseState)
local DefenseTargeting = require(ServerScriptService.Server.Services.Defense.DefenseTargeting)

type ActiveDefenseRecord = DefenseState.ActiveDefenseRecord

local TURRET_PIVOT_HEIGHT = DefenseState.TURRET_PIVOT_HEIGHT
local defensesByUid = DefenseState.DefensesByUid
local getDefenseOriginPosition = DefenseState.GetDefenseOriginPosition
local countStorageAmmo = DefenseState.CountStorageAmmo
local consumeStorageAmmo = DefenseState.ConsumeStorageAmmo
local syncDefenseUiForOwner = DefenseState.SyncDefenseUiForOwner
local broadcastDefenseEffect = DefenseTargeting.BroadcastDefenseEffect
local setSensorColor = DefenseTargeting.SetSensorColor
local updateTurretAimCFrame = DefenseTargeting.UpdateTurretAimCFrame
local findCharacterModelFromPart = DefenseTargeting.FindCharacterModelFromPart
local canDefenseHitPlayer = DefenseTargeting.CanDefenseHitPlayer
local collectCandidateTargets = DefenseTargeting.CollectCandidateTargets
local hasLineOfSight = DefenseTargeting.HasLineOfSight
local isSegmentClear = DefenseTargeting.IsSegmentClear
local isCharacterInvulnerable = DefenseTargeting.IsCharacterInvulnerable
local applyDamageToTarget = DefenseTargeting.ApplyDamageToTarget

local nextBulletSeq = 0

local function fireTurretRound(record: ActiveDefenseRecord, targetModel: Model, targetPart: BasePart): boolean
	local cfg = record.Config
	if targetModel.Parent == nil or targetPart.Parent == nil or isCharacterInvulnerable(targetModel) then
		return false
	end
	local targetHum = targetModel:FindFirstChildOfClass("Humanoid")
	if targetHum == nil or targetHum.Health <= 0 then
		return false
	end

	local targetPos = targetPart.Position
	local muzzlePart = record.Model:FindFirstChild("Muzzle")
	local pivotPos = (record.BaseWorldCF * CFrame.new(0, TURRET_PIVOT_HEIGHT, 0)).Position
	if (targetPos - pivotPos).Magnitude > cfg.Range then
		return false
	end

	local muzzlePos = if muzzlePart and muzzlePart:IsA("BasePart")
		then muzzlePart.Position
		else (pivotPos + (targetPos - pivotPos).Unit * 2.5)
	if not isSegmentClear(pivotPos, muzzlePos, record.Model) then
		muzzlePos = pivotPos
	end

	if
		not hasLineOfSight(pivotPos, targetPart, targetModel, record.Model)
		or not hasLineOfSight(muzzlePos, targetPart, targetModel, record.Model)
	then
		return false
	end

	if not consumeStorageAmmo(record, 1) then
		return false
	end
	syncDefenseUiForOwner(record)

	local delta = targetPos - muzzlePos
	local aimDir = if delta.Magnitude > 0.1 then delta.Unit else record.BaseWorldCF.LookVector
	local speed = cfg.ProjectileSpeed or 190
	local gravity = cfg.ProjectileGravity or 12

	nextBulletSeq += 1
	local bulletId = string.format("turret_%s_%d", string.sub(record.Uid, 1, 8), nextBulletSeq)

	broadcastDefenseEffect("TurretShot", muzzlePos, { targetPos })

	Ballistics.Spawn({
		Id = bulletId,
		Origin = muzzlePos,
		InitialVelocity = aimDir * speed,
		Gravity = gravity,
		MaxLifetime = 0.6,
		ExcludeInstances = { record.Model },
		OnHit = function(hitResult: RaycastResult, _vel: Vector3, _elapsed: number)
			if defensesByUid[record.Uid] ~= record or record.Model.Parent == nil then
				return
			end
			local charModel, humanoid = findCharacterModelFromPart(hitResult.Instance)
			if charModel ~= nil and humanoid ~= nil and humanoid.Health > 0 then
				local plr = Players:GetPlayerFromCharacter(charModel)
				if not canDefenseHitPlayer(record, plr) then
					return
				end
				applyDamageToTarget(record, charModel, humanoid, cfg.Damage)
			end
		end,
	})
	return true
end

local function tickAutoTurret(record: ActiveDefenseRecord, now: number)
	local cfg = record.Config
	if now < record.DisabledUntil then
		record.LockTarget = nil
		record.BurstRemaining = 0
		record.Model:SetAttribute("EmpDisabled", true)
		local pulse = math.floor(now * 6) % 2 == 0
		setSensorColor(record, if pulse then Color3.fromRGB(60, 185, 255) else Color3.fromRGB(25, 75, 130))
		return
	end
	if record.Model:GetAttribute("EmpDisabled") == true then
		record.Model:SetAttribute("EmpDisabled", false)
	end

	if countStorageAmmo(record) < 1 then
		record.LockTarget = nil
		record.BurstRemaining = 0
		setSensorColor(record, Color3.fromRGB(110, 110, 115))
		return
	end

	local pivotPos = (record.BaseWorldCF * CFrame.new(0, TURRET_PIVOT_HEIGHT, 0)).Position
	local bestTarget: { Model: Model, Humanoid: Humanoid, Root: BasePart }? = nil
	local bestDist = cfg.Range + 0.01

	for _, target in collectCandidateTargets(record) do
		local dist = (target.Root.Position - pivotPos).Magnitude
		if dist <= cfg.Range and dist < bestDist then
			if hasLineOfSight(pivotPos, target.Root, target.Model, record.Model) then
				bestDist = dist
				bestTarget = target
			end
		end
	end

	if bestTarget == nil then
		record.LockTarget = nil
		record.BurstRemaining = 0
		setSensorColor(record, Color3.fromRGB(65, 225, 110))
		return
	end

	local targetPos = bestTarget.Root.Position
	updateTurretAimCFrame(record, targetPos)

	if record.LockTarget ~= bestTarget.Model then
		record.LockTarget = bestTarget.Model
		record.LockStartTime = now
		record.BurstRemaining = 0
		if (now - record.LastLockEffectTime) >= 0.4 then
			record.LastLockEffectTime = now
			broadcastDefenseEffect("TurretLock", pivotPos, { targetPos })
		end
	end

	local lockDuration = cfg.LockOnDuration or 0.8
	if (now - record.LockStartTime) < lockDuration then
		setSensorColor(record, Color3.fromRGB(255, 165, 35))
		return
	end

	setSensorColor(record, Color3.fromRGB(255, 45, 45))

	if record.BurstRemaining > 0 then
		if now >= record.NextBurstShotTime then
			record.BurstRemaining -= 1
			record.NextBurstShotTime = now + (cfg.BurstInterval or 0.14)
			if not fireTurretRound(record, bestTarget.Model, bestTarget.Root) then
				record.BurstRemaining = 0
				record.LockTarget = nil
				setSensorColor(record, Color3.fromRGB(65, 225, 110))
				return
			end
			if record.BurstRemaining <= 0 then
				record.LastFireTime = now
			end
		end
		return
	end

	if (now - record.LastFireTime) >= cfg.Cooldown then
		record.BurstRemaining = math.max(0, (cfg.BurstCount or 3) - 1)
		record.NextBurstShotTime = now + (cfg.BurstInterval or 0.14)
		if not fireTurretRound(record, bestTarget.Model, bestTarget.Root) then
			record.BurstRemaining = 0
			record.LockTarget = nil
			setSensorColor(record, Color3.fromRGB(65, 225, 110))
			return
		end
		if record.BurstRemaining <= 0 then
			record.LastFireTime = now
		end
	end
end

local function setDoorIndicatorColor(doorModel: Model, color: Color3)
	local indicator = doorModel:FindFirstChild("DoorIndicator")
	if indicator and indicator:IsA("BasePart") then
		indicator.Color = color
	end
end

local function tickHbhfSensor(record: ActiveDefenseRecord, now: number)
	if now < record.DisabledUntil then
		return
	end
	if record.Model:GetAttribute("EmpDisabled") == true then
		record.Model:SetAttribute("EmpDisabled", false)
		setSensorColor(record, Color3.fromRGB(65, 225, 110))
	end

	local cfg = record.Config
	local sensorPos = getDefenseOriginPosition(record)
	local mountAttr = record.Model:GetAttribute("MountSurface")
	local isCeiling = mountAttr == "Ceiling" or (record.PieceRef ~= nil and record.PieceRef.MountSurface == "Ceiling")
	local scanDir = if isCeiling then Vector3.new(0, -1, 0) else record.BaseWorldCF.LookVector
	local maxAngleDeg = cfg.ConeHalfAngleDeg or 75
	local detected = false

	for _, target in collectCandidateTargets(record) do
		if isCharacterInvulnerable(target.Model) then
			continue
		end
		local delta = target.Root.Position - sensorPos
		local dist = delta.Magnitude
		if dist > 0.1 and dist <= cfg.Range then
			local unitDir = delta / dist
			local angleDeg = math.deg(math.acos(math.clamp(scanDir:Dot(unitDir), -1, 1)))
			if
				(dist <= 6 or angleDeg <= maxAngleDeg)
				and hasLineOfSight(sensorPos, target.Root, target.Model, record.Model)
			then
				detected = true
				break
			end
		end
	end

	if not detected then
		setSensorColor(record, Color3.fromRGB(65, 225, 110))
		return
	end

	setSensorColor(record, Color3.fromRGB(255, 165, 45))
	local signalRadius = cfg.SignalRadius or 24
	local doorPositions: { Vector3 } = {}

	for _, other in defensesByUid do
		if other.Model.Parent == nil or other.PieceType ~= "smart_door" then
			continue
		end
		if now < other.DisabledUntil then
			continue
		end
		local sameOwner = if record.IsQaTest
			then other.IsQaTest
			else (other.OwnerUserId == record.OwnerUserId and other.IsRaidInstance == record.IsRaidInstance)
		if not sameOwner then
			continue
		end
		local doorPos = getDefenseOriginPosition(other)
		if (doorPos - sensorPos).Magnitude <= signalRadius then
			local openDur = other.Config.OpenDuration or 5.0
			other.OpenUntil = now + openDur
			if not other.IsDoorOpen then
				other.IsDoorOpen = true
				BuildingGeometry.SetDoorOpen(other.Model, true)
				setDoorIndicatorColor(other.Model, Color3.fromRGB(65, 220, 110))
			end
			table.insert(doorPositions, doorPos)
		end
	end

	if (now - record.LastFireTime) >= cfg.Cooldown then
		record.LastFireTime = now
		broadcastDefenseEffect("SmartDoorSignal", sensorPos, doorPositions)
	end
end

local function tickSmartDoor(record: ActiveDefenseRecord, now: number)
	if now < record.DisabledUntil then
		return
	end
	if record.Model:GetAttribute("EmpDisabled") == true and record.Model:GetAttribute("EmpSavedDoorOpen") == nil then
		record.Model:SetAttribute("EmpDisabled", false)
		local openNow = record.Model:GetAttribute("DoorOpen") == true
		record.IsDoorOpen = openNow
		setDoorIndicatorColor(
			record.Model,
			if openNow then Color3.fromRGB(65, 220, 110) else Color3.fromRGB(220, 65, 65)
		)
	end
	if record.IsDoorOpen and now >= record.OpenUntil then
		record.IsDoorOpen = false
		BuildingGeometry.SetDoorOpen(record.Model, false)
		setDoorIndicatorColor(record.Model, Color3.fromRGB(220, 65, 65))
	end
end

local Turrets = {}

Turrets.TickAutoTurret = tickAutoTurret
Turrets.TickHbhfSensor = tickHbhfSensor
Turrets.TickSmartDoor = tickSmartDoor
Turrets.SetDoorIndicatorColor = setDoorIndicatorColor

return Turrets
