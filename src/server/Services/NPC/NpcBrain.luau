--!strict
-- ИИ NPC: патруль, возврат, обход препятствий, шаги охранника и животных.
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local SurvivalService = require(ServerScriptService.Server.Services.SurvivalService)
local NpcCommon = require(ServerScriptService.Server.Services.NPC.NpcCommon)
local NpcCombat = require(ServerScriptService.Server.Services.NPC.NpcCombat)

type ActiveNpcRecord = NpcCommon.ActiveNpcRecord

local LOOT_LOST_LOS_TIMEOUT = NpcCommon.LOOT_LOST_LOS_TIMEOUT
local GUARD_ALERT_DELAY = NpcCommon.GUARD_ALERT_DELAY
local FLEE_DURATION = NpcCommon.FLEE_DURATION
local OUT_OF_COMBAT_REGEN_PER_TICK = NpcCommon.OUT_OF_COMBAT_REGEN_PER_TICK
local STUCK_CHECK_INTERVAL = NpcCommon.STUCK_CHECK_INTERVAL
local STUCK_MIN_MOVE_DIST = NpcCommon.STUCK_MIN_MOVE_DIST
local AVOIDANCE_DURATION = NpcCommon.AVOIDANCE_DURATION
local rng = NpcCommon.Rng
local getAlivePlayerParts = NpcCommon.GetAlivePlayerParts
local raycastGroundY = NpcCommon.RaycastGroundY
local hasLineOfSight = NpcCommon.HasLineOfSight
local findNearestPlayer = NpcCommon.FindNearestPlayer
local fireGuardBurst = NpcCombat.FireGuardBurst
local updateHpBar = NpcCombat.UpdateHpBar

local function findSafeGroundWaypoint(
	center: Vector3,
	minDist: number,
	maxDist: number,
	exclude: { Instance }
): Vector3?
	for _ = 1, 6 do
		local angle = rng:NextNumber(0, math.pi * 2)
		local dist = rng:NextNumber(minDist, maxDist)
		local cx = center.X + math.cos(angle) * dist
		local cz = center.Z + math.sin(angle) * dist
		local gy = raycastGroundY(cx, center.Y, cz, exclude)
		if gy ~= nil then
			return Vector3.new(cx, gy, cz)
		end
	end
	return nil
end

local function stepPatrol(record: ActiveNpcRecord, now: number, exclude: { Instance })
	record.Humanoid.AutoRotate = true
	record.Humanoid.WalkSpeed = record.Config.WalkSpeed

	if record.Humanoid.Health < record.Config.MaxHealth then
		record.Humanoid.Health =
			math.min(record.Config.MaxHealth, record.Humanoid.Health + OUT_OF_COMBAT_REGEN_PER_TICK)
	end

	if now >= record.NextMoveTime then
		record.NextMoveTime = now + rng:NextNumber(2.8, 5.2)
		local wp = findSafeGroundWaypoint(record.Marker.SpawnPosition, 3, record.Marker.PatrolRadius, exclude)
		if wp ~= nil then
			record.Humanoid:MoveTo(wp)
		end
	end
end

local function isForwardPathClear(origin: Vector3, dirUnit: Vector3, checkDist: number, exclude: { Instance }): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = exclude

	local probeOrigin = origin + Vector3.new(0, 1.5, 0)
	local hit = Workspace:Raycast(probeOrigin, dirUnit * checkDist, params)
	if hit == nil then
		return true
	end
	if hit.Instance.CanCollide == false or hit.Instance:IsA("Terrain") then
		return hit.Instance.CanCollide == false
	end
	return false
end

local function pickAvoidanceWaypoint(
	myPos: Vector3,
	forwardDir: Vector3,
	stepDist: number,
	exclude: { Instance }
): Vector3?
	for _, angleDeg in { 55, -55, 95, -95, 130, -130 } do
		local rotated = (CFrame.Angles(0, math.rad(angleDeg), 0) * forwardDir).Unit
		if isForwardPathClear(myPos, rotated, math.min(7.5, stepDist), exclude) then
			local cand = myPos + rotated * stepDist
			local gy = raycastGroundY(cand.X, myPos.Y, cand.Z, exclude)
			if gy ~= nil then
				return Vector3.new(cand.X, gy, cand.Z)
			end
		end
	end
	return nil
end

local function resolveStuckAndMove(record: ActiveNpcRecord, now: number, desiredGoal: Vector3, exclude: { Instance })
	local myPos = record.RootPart.Position
	if now < record.AvoidanceUntil and record.AvoidanceGoal ~= nil then
		local horizToAvoid =
			Vector3.new(record.AvoidanceGoal.X - myPos.X, 0, record.AvoidanceGoal.Z - myPos.Z).Magnitude
		if horizToAvoid > 3.0 then
			record.Humanoid:MoveTo(record.AvoidanceGoal)
			return
		end
		record.AvoidanceGoal = nil
		record.AvoidanceUntil = 0
	end

	local flatDelta = Vector3.new(desiredGoal.X - myPos.X, 0, desiredGoal.Z - myPos.Z)
	local goalDist = flatDelta.Magnitude
	if (now - record.LastStuckCheckTime) >= STUCK_CHECK_INTERVAL then
		local movedHoriz = Vector3.new(myPos.X - record.LastStuckPos.X, 0, myPos.Z - record.LastStuckPos.Z).Magnitude
		record.LastStuckCheckTime = now
		record.LastStuckPos = myPos

		if goalDist > 4.0 and movedHoriz < STUCK_MIN_MOVE_DIST then
			local dir = flatDelta.Unit
			local detour = pickAvoidanceWaypoint(myPos, dir, 12, exclude)
			if detour ~= nil then
				record.AvoidanceGoal = detour
				record.AvoidanceUntil = now + AVOIDANCE_DURATION
				record.Humanoid.Jump = true
				record.Humanoid:MoveTo(detour)
				return
			end
			record.Humanoid.Jump = true
		end
	end

	if goalDist > 4.0 and not isForwardPathClear(myPos, flatDelta.Unit, 3.5, exclude) then
		local detour = pickAvoidanceWaypoint(myPos, flatDelta.Unit, 10, exclude)
		if detour ~= nil then
			record.AvoidanceGoal = detour
			record.AvoidanceUntil = now + 0.9
			record.Humanoid:MoveTo(detour)
			return
		end
	end

	record.Humanoid:MoveTo(desiredGoal)
end

local function stepReturn(record: ActiveNpcRecord, now: number, exclude: { Instance })
	record.Humanoid.AutoRotate = true
	record.Humanoid.WalkSpeed = record.Config.RunSpeed

	local spawnPos = record.Marker.SpawnPosition
	local distHome = (Vector3.new(record.RootPart.Position.X, spawnPos.Y, record.RootPart.Position.Z) - spawnPos).Magnitude
	if distHome <= 6 or (now - record.ReturnStartedAt) >= 10 then
		record.State = "Patrol"
		record.TargetPlayer = nil
		record.AvoidanceGoal = nil
		record.AvoidanceUntil = 0
		record.NextMoveTime = now + 1.0
		return
	end

	resolveStuckAndMove(record, now, spawnPos, exclude)
end

local function faceTargetYaw(hrp: BasePart, targetPos: Vector3)
	local pos = hrp.Position
	local flatTarget = Vector3.new(targetPos.X, pos.Y, targetPos.Z)
	if (flatTarget - pos).Magnitude > 0.1 then
		hrp.CFrame = CFrame.lookAt(pos, flatTarget)
	end
end

local function stepRangedGuard(record: ActiveNpcRecord, now: number, exclude: { Instance })
	local cfg = record.Config
	local myPos = record.RootPart.Position
	local eyeOrigin = record.Head.Position

	local delayMin = cfg.ReactionDelayMin or GUARD_ALERT_DELAY
	local delayMax = cfg.ReactionDelayMax or 0.6

	if record.State == "Patrol" then
		stepPatrol(record, now, exclude)
		local foundPlayer = findNearestPlayer(eyeOrigin, cfg.DetectionRadius, true, exclude)
		if foundPlayer ~= nil then
			record.TargetPlayer = foundPlayer
			record.State = "Alert"
			record.AlertUntil = now + rng:NextNumber(delayMin, delayMax)
			record.LastSeenTime = now
			record.Humanoid:MoveTo(myPos)
		end
		return
	end

	if record.State == "Return" then
		local foundPlayer = findNearestPlayer(eyeOrigin, cfg.DetectionRadius * 0.85, true, exclude)
		if foundPlayer ~= nil then
			record.TargetPlayer = foundPlayer
			record.State = "Alert"
			record.AlertUntil = now + rng:NextNumber(delayMin, delayMax)
			record.LastSeenTime = now
			record.Humanoid:MoveTo(myPos)
			return
		end
		stepReturn(record, now, exclude)
		return
	end

	local targetPlayer = record.TargetPlayer
	if targetPlayer == nil then
		record.State = "Return"
		record.ReturnStartedAt = now
		return
	end
	local targetChar, targetHrp = getAlivePlayerParts(targetPlayer)
	if targetChar == nil or targetHrp == nil then
		record.State = "Return"
		record.ReturnStartedAt = now
		record.TargetPlayer = nil
		return
	end

	local targetPos = targetHrp.Position
	local dist = (targetPos - myPos).Magnitude
	local distHome = (myPos - record.Marker.SpawnPosition).Magnitude
	if dist > cfg.ChaseRadius or distHome > (cfg.ChaseRadius + record.Marker.PatrolRadius) then
		record.State = "Return"
		record.ReturnStartedAt = now
		record.TargetPlayer = nil
		return
	end

	local hasLos = hasLineOfSight(eyeOrigin, targetHrp, targetChar, exclude)
	if hasLos then
		record.LastSeenTime = now
	elseif (now - record.LastSeenTime) > LOOT_LOST_LOS_TIMEOUT then
		record.State = "Return"
		record.ReturnStartedAt = now
		record.TargetPlayer = nil
		return
	end

	record.Humanoid.AutoRotate = false
	faceTargetYaw(record.RootPart, targetPos)

	if record.State == "Alert" then
		if now >= record.AlertUntil then
			if hasLos then
				record.State = "Combat"
			else
				record.State = "Patrol"
				record.TargetPlayer = nil
			end
		end
		return
	end

	-- Combat state
	record.Humanoid.WalkSpeed = cfg.RunSpeed
	if now >= record.NextMoveTime then
		record.NextMoveTime = now + rng:NextNumber(1.1, 1.9)
		if rng:NextNumber() < 0.35 then
			record.StrafeSign = -record.StrafeSign
		end
		local flatDelta = Vector3.new(targetPos.X - myPos.X, 0, targetPos.Z - myPos.Z)
		local dirFlat = if flatDelta.Magnitude > 0.1 then flatDelta.Unit else Vector3.new(0, 0, -1)
		local rightVec = Vector3.new(-dirFlat.Z, 0, dirFlat.X)

		local desiredGoal: Vector3
		if dist < 14 then
			desiredGoal = myPos - dirFlat * 10 + rightVec * (record.StrafeSign * 5)
		elseif dist > 36 or not hasLos then
			desiredGoal = targetPos - dirFlat * 22 + rightVec * (record.StrafeSign * 6)
		else
			desiredGoal = myPos + rightVec * (record.StrafeSign * 10)
		end

		local gy = raycastGroundY(desiredGoal.X, myPos.Y, desiredGoal.Z, exclude)
		if gy ~= nil then
			record.Humanoid:MoveTo(Vector3.new(desiredGoal.X, gy, desiredGoal.Z))
		end
	end

	if record.ReloadingUntil > 0 then
		if now < record.ReloadingUntil then
			return
		end
		record.ReloadingUntil = 0
		record.AmmoInMag = cfg.MagazineSize or 9
		updateHpBar(record, record.Humanoid.Health)
	end

	if hasLos and dist <= cfg.AttackRange and now >= record.NextAttackTime and not record.BurstActive then
		if record.AmmoInMag <= 0 then
			record.ReloadingUntil = now + (cfg.ReloadDuration or 2.3)
			if record.HpLabel ~= nil then
				record.HpLabel.Text = "RELOADING..."
			end
			return
		end
		record.NextAttackTime = now + cfg.AttackCooldown
		fireGuardBurst(record, targetChar, targetHrp)
	end
end

local function stepMeleeAnimal(record: ActiveNpcRecord, now: number, exclude: { Instance })
	local cfg = record.Config
	local myPos = record.RootPart.Position
	record.Humanoid.AutoRotate = true

	if record.State == "Patrol" then
		stepPatrol(record, now, exclude)
		local foundPlayer = findNearestPlayer(record.Head.Position, cfg.DetectionRadius, true, exclude)
		if foundPlayer ~= nil then
			record.TargetPlayer = foundPlayer
			record.State = "Chase"
			record.LastSeenTime = now
		end
		return
	end

	if record.State == "Return" then
		stepReturn(record, now, exclude)
		return
	end

	local targetPlayer = record.TargetPlayer
	if targetPlayer == nil then
		record.State = "Return"
		record.ReturnStartedAt = now
		return
	end
	local targetChar, targetHrp, targetHum = getAlivePlayerParts(targetPlayer)
	if targetChar == nil or targetHrp == nil or targetHum == nil then
		record.State = "Return"
		record.ReturnStartedAt = now
		record.TargetPlayer = nil
		return
	end

	local targetPos = targetHrp.Position
	local dist = (targetPos - myPos).Magnitude
	local distHome = (myPos - record.Marker.SpawnPosition).Magnitude
	if dist > cfg.ChaseRadius or distHome > (cfg.ChaseRadius + record.Marker.PatrolRadius) then
		record.State = "Return"
		record.ReturnStartedAt = now
		record.TargetPlayer = nil
		return
	end

	record.Humanoid.WalkSpeed = cfg.RunSpeed
	resolveStuckAndMove(record, now, targetPos, exclude)

	if dist <= cfg.AttackRange and now >= record.NextAttackTime then
		if hasLineOfSight(record.Head.Position, targetHrp, targetChar, exclude) then
			record.NextAttackTime = now + cfg.AttackCooldown
			CreativeService.ApplyPlayerDamage(targetHum, cfg.Damage)
			if cfg.BleedDuration ~= nil and cfg.BleedDps ~= nil then
				SurvivalService.ApplyBleeding(targetPlayer, cfg.BleedDuration, cfg.BleedDps)
			end
		end
	end
end

local function stepPassiveAnimal(record: ActiveNpcRecord, now: number, exclude: { Instance })
	local cfg = record.Config
	local myPos = record.RootPart.Position
	record.Humanoid.AutoRotate = true

	if record.State == "Flee" then
		record.Humanoid.WalkSpeed = cfg.RunSpeed
		local nearestPlayer, _, nearestHrp, nearestDist = findNearestPlayer(myPos, cfg.ChaseRadius, false, exclude)
		if nearestPlayer ~= nil and nearestHrp ~= nil and nearestDist <= cfg.DetectionRadius then
			record.ThreatPosition = nearestHrp.Position
			record.StateUntil = math.max(record.StateUntil, now + 3.0)
		end

		if now >= record.StateUntil and (nearestPlayer == nil or nearestDist > cfg.DetectionRadius * 1.4) then
			record.State = "Return"
			record.ReturnStartedAt = now
			return
		end

		if now >= record.NextMoveTime then
			record.NextMoveTime = now + 0.8
			local threatPos = record.ThreatPosition or (myPos + Vector3.new(1, 0, 0))
			local away = Vector3.new(myPos.X - threatPos.X, 0, myPos.Z - threatPos.Z)
			local awayDir = if away.Magnitude > 0.1
				then away.Unit
				else Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)).Unit

			local spawnPos = record.Marker.SpawnPosition
			local maxDrift = record.Marker.PatrolRadius * 1.8
			local curThreatDist = Vector3.new(myPos.X - threatPos.X, 0, myPos.Z - threatPos.Z).Magnitude

			local bestGoal: Vector3? = nil
			local bestScore = -1e9
			for _, angleDeg in { 0, 30, -30, 60, -60, 90, -90, 120, -120 } do
				local rotated = (CFrame.Angles(0, math.rad(angleDeg), 0) * awayDir).Unit
				if isForwardPathClear(myPos, rotated, 8.0, exclude) then
					local candidate = myPos + rotated * 22
					local gy = raycastGroundY(candidate.X, myPos.Y, candidate.Z, exclude)
					if gy ~= nil then
						local candThreatDist =
							Vector3.new(candidate.X - threatPos.X, 0, candidate.Z - threatPos.Z).Magnitude
						local candHomeDist =
							Vector3.new(candidate.X - spawnPos.X, 0, candidate.Z - spawnPos.Z).Magnitude
						local driftPenalty = math.max(0, candHomeDist - maxDrift) * 0.6
						local score = (candThreatDist - curThreatDist) - driftPenalty
						if score > bestScore then
							bestScore = score
							bestGoal = Vector3.new(candidate.X, gy, candidate.Z)
						end
					end
				end
			end

			if bestGoal ~= nil then
				resolveStuckAndMove(record, now, bestGoal, exclude)
			end
		end
		return
	end

	if record.State == "Return" then
		local nearThreat, _, nearHrp = findNearestPlayer(myPos, cfg.DetectionRadius, false, exclude)
		if nearThreat ~= nil and nearHrp ~= nil then
			record.ThreatPosition = nearHrp.Position
			record.State = "Flee"
			record.StateUntil = now + FLEE_DURATION
			return
		end
		stepReturn(record, now, exclude)
		return
	end

	-- Patrol
	stepPatrol(record, now, exclude)
	local foundPlayer, foundChar, foundHrp, foundDist = findNearestPlayer(myPos, cfg.DetectionRadius, false, exclude)
	if foundPlayer ~= nil and foundChar ~= nil and foundHrp ~= nil then
		if
			foundDist <= cfg.DetectionRadius * 0.65
			or hasLineOfSight(record.Head.Position, foundHrp, foundChar, exclude)
		then
			record.ThreatPosition = foundHrp.Position
			record.State = "Flee"
			record.StateUntil = now + FLEE_DURATION
			record.NextMoveTime = 0
		end
	end
end

local NpcBrain = {}

NpcBrain.StepRangedGuard = stepRangedGuard
NpcBrain.StepMeleeAnimal = stepMeleeAnimal
NpcBrain.StepPassiveAnimal = stepPassiveAnimal

return NpcBrain
