--!strict
-- Стрельба охранника (очередь, трассеры, попадания) и HP-бар NPC.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Ballistics = require(ReplicatedStorage.Shared.Ballistics)
local Net = require(ReplicatedStorage.Shared.Net)
local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local NpcCommon = require(ServerScriptService.Server.Services.NPC.NpcCommon)

type ActiveNpcRecord = NpcCommon.ActiveNpcRecord

local TRACER_BROADCAST_RADIUS = NpcCommon.TRACER_BROADCAST_RADIUS
local rng = NpcCommon.Rng
local getAlivePlayerParts = NpcCommon.GetAlivePlayerParts
local buildEnvironmentExcludeList = NpcCommon.BuildEnvironmentExcludeList
local hasLineOfSight = NpcCommon.HasLineOfSight

local nextBulletSeq = 0

local function broadcastNpcTracer(origin: Vector3, endPos: Vector3)
	local effectEvent = Net.GetEvent(Net.Events.AttackEffect)
	for _, player in Players:GetPlayers() do
		local _, hrp = getAlivePlayerParts(player)
		if hrp then
			local pos = hrp.Position
			if
				(pos - origin).Magnitude <= TRACER_BROADCAST_RADIUS
				or (pos - endPos).Magnitude <= TRACER_BROADCAST_RADIUS
			then
				effectEvent:FireClient(player, nil, "pipe_pistol", origin, endPos, false, false)
			end
		end
	end
end

local function computeSpreadDirection(baseDir: Vector3, spreadDeg: number): Vector3
	if spreadDeg <= 0 then
		return baseDir.Unit
	end
	local spreadRad = math.rad(spreadDeg)
	local yaw = rng:NextNumber(-spreadRad, spreadRad)
	local pitch = rng:NextNumber(-spreadRad, spreadRad)
	local baseCF = CFrame.lookAt(Vector3.zero, baseDir)
	return (baseCF * CFrame.Angles(pitch, yaw, 0)).LookVector.Unit
end

local function findPlayerFromHit(inst: Instance): (Player?, Humanoid?)
	local current: Instance? = inst
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") then
			local plr = Players:GetPlayerFromCharacter(current)
			if plr ~= nil then
				local _, _, hum = getAlivePlayerParts(plr)
				return plr, hum
			end
		end
		current = current.Parent
	end
	return nil, nil
end

local function fireGuardBurst(record: ActiveNpcRecord, targetChar: Model, targetHrp: BasePart)
	local cfg = record.Config
	local burstCount = cfg.BurstCount or 3
	local burstInterval = cfg.BurstInterval or 0.16
	local spreadDeg = cfg.SpreadDeg or 4.0
	local firstShotMult = cfg.FirstShotSpreadMultiplier or 1.6
	local reloadDuration = cfg.ReloadDuration or 2.3
	local speed = cfg.ProjectileSpeed or 210
	local gravity = cfg.ProjectileGravity or 12

	if record.ActiveBurstThread ~= nil then
		if coroutine.status(record.ActiveBurstThread) == "suspended" then
			task.cancel(record.ActiveBurstThread)
		end
		record.ActiveBurstThread = nil
	end

	record.BurstActive = true
	local burstThread: thread
	burstThread = task.spawn(function()
		for i = 1, burstCount do
			if not record.Alive or record.State ~= "Combat" or record.AmmoInMag <= 0 then
				break
			end
			if targetChar.Parent == nil or targetHrp.Parent == nil then
				break
			end
			local targetPlr = Players:GetPlayerFromCharacter(targetChar)
			if targetPlr == nil or getAlivePlayerParts(targetPlr) == nil then
				break
			end

			local exclude = buildEnvironmentExcludeList()
			if not hasLineOfSight(record.Head.Position, targetHrp, targetChar, exclude) then
				break
			end

			local muzzlePart = record.Muzzle
			local muzzlePos = if muzzlePart and muzzlePart.Parent then muzzlePart.Position else record.Head.Position
			local aimPoint = targetHrp.Position + Vector3.new(0, 0.5, 0)
			local rawDir = aimPoint - muzzlePos
			if rawDir.Magnitude > 0.1 then
				record.AmmoInMag = math.max(0, record.AmmoInMag - 1)
				local progress = if burstCount > 1 then (i - 1) / (burstCount - 1) else 1
				local shotSpread = spreadDeg * (firstShotMult + (1.0 - firstShotMult) * progress)
				local shotDir = computeSpreadDirection(rawDir.Unit, shotSpread)
				nextBulletSeq += 1
				local bulletId = string.format("npc_%s_%d", record.Id, nextBulletSeq)

				Ballistics.Spawn({
					Id = bulletId,
					Origin = muzzlePos,
					InitialVelocity = shotDir * speed,
					Gravity = gravity,
					MaxLifetime = 1.2,
					ExcludeInstances = exclude,
					OnHit = function(hitResult: RaycastResult)
						broadcastNpcTracer(muzzlePos, hitResult.Position)
						local hitPlayer, hitHum = findPlayerFromHit(hitResult.Instance)
						if hitPlayer ~= nil and hitHum ~= nil and hitHum.Health > 0 then
							local hitChar = hitPlayer.Character
							if
								hitPlayer:GetAttribute("InRaid") ~= true
								and hitChar ~= nil
								and hitChar:GetAttribute("RaidInvulnerable") ~= true
								and hitChar:FindFirstChildOfClass("ForceField") == nil
							then
								CreativeService.ApplyPlayerDamage(hitHum, cfg.Damage)
							end
						end
					end,
					OnExpire = function(endPos: Vector3)
						broadcastNpcTracer(muzzlePos, endPos)
					end,
				})
			end

			if record.AmmoInMag <= 0 then
				record.ReloadingUntil = os.clock() + reloadDuration
				local hpLabel = record.HpLabel
				if hpLabel ~= nil then
					hpLabel.Text = "RELOADING..."
				end
				break
			end

			if i < burstCount then
				task.wait(burstInterval)
			end
		end
		if record.ActiveBurstThread == burstThread then
			record.ActiveBurstThread = nil
		end
		record.BurstActive = false
	end)
	record.ActiveBurstThread = burstThread
end

local function updateHpBar(record: ActiveNpcRecord, currentHp: number)
	if not record.HpBillboard or not record.HpFill or not record.HpLabel then
		return
	end
	local maxHp = record.Config.MaxHealth
	if currentHp <= 0 then
		record.HpBillboard.Enabled = false
		return
	end
	if currentHp < maxHp then
		record.HpBillboard.Enabled = true
	end
	local ratio = math.clamp(currentHp / math.max(1, maxHp), 0, 1)
	record.HpFill.Size = UDim2.fromScale(ratio, 1)
	if ratio > 0.5 then
		record.HpFill.BackgroundColor3 = Color3.fromRGB(80, 205, 95)
	elseif ratio > 0.25 then
		record.HpFill.BackgroundColor3 = Color3.fromRGB(235, 185, 55)
	else
		record.HpFill.BackgroundColor3 = Color3.fromRGB(220, 65, 65)
	end
	if record.ReloadingUntil > os.clock() then
		record.HpLabel.Text = "RELOADING..."
	else
		record.HpLabel.Text = string.format("%d / %d", math.ceil(currentHp), math.ceil(maxHp))
	end
end

local NpcCombat = {}

NpcCombat.FireGuardBurst = fireGuardBurst
NpcCombat.UpdateHpBar = updateHpBar

return NpcCombat
