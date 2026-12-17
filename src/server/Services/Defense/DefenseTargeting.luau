--!strict
-- Поиск целей, LOS, урон/замедление, наведение турели и эффекты обороны.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local DefenseState = require(ServerScriptService.Server.Services.Defense.DefenseState)

type ActiveDefenseRecord = DefenseState.ActiveDefenseRecord
type SlowState = DefenseState.SlowState

local EFFECT_BROADCAST_RADIUS = DefenseState.EFFECT_BROADCAST_RADIUS
local TURRET_PIVOT_HEIGHT = DefenseState.TURRET_PIVOT_HEIGHT
local MAX_LOS_PASSES = DefenseState.MAX_LOS_PASSES
local TURRET_LOCAL_HEAD = DefenseState.TURRET_LOCAL_HEAD
local TURRET_LOCAL_DRUM = DefenseState.TURRET_LOCAL_DRUM
local TURRET_LOCAL_BARREL = DefenseState.TURRET_LOCAL_BARREL
local TURRET_LOCAL_MUZZLE = DefenseState.TURRET_LOCAL_MUZZLE
local TURRET_LOCAL_SENSOR = DefenseState.TURRET_LOCAL_SENSOR
local slowStates = DefenseState.SlowStates
local raidHooks = DefenseState.RaidHooks

local nextSlowToken = 0

local function broadcastDefenseEffect(effectKind: string, origin: Vector3, targetPositions: { Vector3 })
	local evt = Net.GetEvent(Net.Events.DefenseEffect)
	for _, plr in Players:GetPlayers() do
		local char = plr.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if hrp and hrp:IsA("BasePart") and (hrp.Position - origin).Magnitude <= EFFECT_BROADCAST_RADIUS then
			evt:FireClient(plr, effectKind, origin, targetPositions)
		end
	end
end

local function setSensorColor(record: ActiveDefenseRecord, color: Color3)
	local sensor = record.Model:FindFirstChild("SensorLight")
	if sensor and sensor:IsA("BasePart") then
		sensor.Color = color
	end
end

local function updateTurretAimCFrame(record: ActiveDefenseRecord, lookTargetPos: Vector3?)
	local pivotWorldCF = record.BaseWorldCF * CFrame.new(0, TURRET_PIVOT_HEIGHT, 0)
	local aimCF: CFrame
	if lookTargetPos ~= nil then
		local delta = lookTargetPos - pivotWorldCF.Position
		if delta.Magnitude > 0.1 then
			aimCF = CFrame.lookAt(pivotWorldCF.Position, lookTargetPos)
		else
			aimCF = pivotWorldCF
		end
	else
		aimCF = pivotWorldCF
	end

	local mapping: { { Name: string, Offset: CFrame } } = {
		{ Name = "TurretHead", Offset = TURRET_LOCAL_HEAD },
		{ Name = "AmmoDrum", Offset = TURRET_LOCAL_DRUM },
		{ Name = "TurretBarrel", Offset = TURRET_LOCAL_BARREL },
		{ Name = "Muzzle", Offset = TURRET_LOCAL_MUZZLE },
		{ Name = "SensorLight", Offset = TURRET_LOCAL_SENSOR },
	}
	for _, entry in mapping do
		local part = record.Model:FindFirstChild(entry.Name)
		if part and part:IsA("BasePart") then
			part.CFrame = aimCF * entry.Offset
		end
	end
end

local function findCharacterModelFromPart(inst: Instance): (Model?, Humanoid?)
	local current: Instance? = inst
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") then
			local humanoid = current:FindFirstChildOfClass("Humanoid")
			if humanoid ~= nil then
				return current, humanoid
			end
		end
		current = current.Parent
	end
	return nil, nil
end

local function canDefenseHitPlayer(record: ActiveDefenseRecord, plr: Player?): boolean
	if plr == nil then
		return true
	end
	if record.IsQaTest or record.AllowOwnerTarget then
		return true
	end
	return plr.UserId ~= record.OwnerUserId
end

local function collectCandidateTargets(
	record: ActiveDefenseRecord
): { { Model: Model, Humanoid: Humanoid, Root: BasePart } }
	local targets: { { Model: Model, Humanoid: Humanoid, Root: BasePart } } = {}
	local seen: { [Model]: boolean } = {}

	local function considerModel(charModel: Model?)
		if charModel == nil or charModel.Parent == nil or seen[charModel] then
			return
		end
		seen[charModel] = true
		local humanoid = charModel:FindFirstChildOfClass("Humanoid")
		local hrp = charModel:FindFirstChild("HumanoidRootPart")
		if
			humanoid == nil
			or not SecurityService.IsFiniteNumber(humanoid.Health)
			or humanoid.Health <= 0
			or hrp == nil
			or not hrp:IsA("BasePart")
		then
			return
		end

		local plr = Players:GetPlayerFromCharacter(charModel)
		if not canDefenseHitPlayer(record, plr) then
			return
		end

		table.insert(targets, {
			Model = charModel,
			Humanoid = humanoid,
			Root = hrp,
		})
	end

	for _, plr in Players:GetPlayers() do
		considerModel(plr.Character)
	end

	local dummiesFolder = Workspace:FindFirstChild("TestDummies")
	if dummiesFolder ~= nil then
		for _, child in dummiesFolder:GetChildren() do
			if child:IsA("Model") then
				considerModel(child)
			end
		end
	end

	return targets
end

local function hasLineOfSight(origin: Vector3, targetPart: BasePart, targetModel: Model, defenseModel: Model): boolean
	local delta = targetPart.Position - origin
	if delta.Magnitude <= 0.1 then
		return true
	end

	local excludeList: { Instance } = { defenseModel }
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeList

	for _ = 1, MAX_LOS_PASSES do
		local hit = Workspace:Raycast(origin, delta, params)
		if hit == nil then
			return true
		end
		if hit.Instance:IsDescendantOf(targetModel) then
			return true
		end
		if
			hit.Instance:GetAttribute("SmokeVolume") == true or CollectionService:HasTag(hit.Instance, "SmokeVolume")
		then
			return false
		end
		if hit.Instance.CanCollide == false and not hit.Instance:IsA("Terrain") then
			table.insert(excludeList, hit.Instance)
			params.FilterDescendantsInstances = excludeList
		else
			return false
		end
	end

	return false
end

local function isSegmentClear(fromPos: Vector3, toPos: Vector3, defenseModel: Model): boolean
	local delta = toPos - fromPos
	if delta.Magnitude <= 0.05 then
		return true
	end

	local excludeList: { Instance } = { defenseModel }
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeList

	for _ = 1, MAX_LOS_PASSES do
		local hit = Workspace:Raycast(fromPos, delta, params)
		if hit == nil then
			return true
		end
		if
			hit.Instance:GetAttribute("SmokeVolume") == true or CollectionService:HasTag(hit.Instance, "SmokeVolume")
		then
			return false
		end
		if hit.Instance.CanCollide == false and not hit.Instance:IsA("Terrain") then
			table.insert(excludeList, hit.Instance)
			params.FilterDescendantsInstances = excludeList
		else
			return false
		end
	end

	return false
end

local function isCharacterInvulnerable(targetModel: Model): boolean
	return targetModel:GetAttribute("RaidInvulnerable") == true
		or targetModel:FindFirstChildOfClass("ForceField") ~= nil
end

local function applyDamageToTarget(record: ActiveDefenseRecord, targetModel: Model, humanoid: Humanoid, amount: number)
	if humanoid.Health <= 0 or amount <= 0 or isCharacterInvulnerable(targetModel) then
		return
	end
	if record.OwnerUserId ~= 0 then
		targetModel:SetAttribute("LastAttackerUserId", record.OwnerUserId)
	end
	targetModel:SetAttribute("LastDamageSource", string.format("Killed by %s", record.Config.Name))
	CreativeService.ApplyPlayerDamage(humanoid, amount)
	local hitPlayer = Players:GetPlayerFromCharacter(targetModel)
	if hitPlayer ~= nil then
		raidHooks.NotifyRaiderDamaged(hitPlayer)
	end
end

local function applySlowToHumanoid(humanoid: Humanoid, multiplier: number, duration: number)
	local existing = slowStates[humanoid]
	local targetModel = humanoid.Parent
	local player = if targetModel and targetModel:IsA("Model") then Players:GetPlayerFromCharacter(targetModel) else nil
	local baseSpeed = if player ~= nil
		then (if player:GetAttribute("IsSprinting") == true then Config.SPRINT_WALK_SPEED else Config.BASE_WALK_SPEED)
		elseif existing ~= nil then existing.BaseSpeed
		else humanoid.WalkSpeed
	nextSlowToken += 1
	local token = nextSlowToken

	slowStates[humanoid] = {
		BaseSpeed = baseSpeed,
		Token = token,
	}
	humanoid:SetAttribute("SlowMultiplier", multiplier)
	humanoid.WalkSpeed = math.max(2, baseSpeed * multiplier)

	task.delay(duration, function()
		local current = slowStates[humanoid]
		if current ~= nil and current.Token == token then
			slowStates[humanoid] = nil
			humanoid:SetAttribute("SlowMultiplier", nil)
			if humanoid.Parent ~= nil and humanoid.Health > 0 then
				if player ~= nil then
					humanoid.WalkSpeed = if player:GetAttribute("IsSprinting") == true
						then Config.SPRINT_WALK_SPEED
						else Config.BASE_WALK_SPEED
				else
					humanoid.WalkSpeed = current.BaseSpeed
				end
			end
		end
	end)
end

local DefenseTargeting = {}

DefenseTargeting.BroadcastDefenseEffect = broadcastDefenseEffect
DefenseTargeting.SetSensorColor = setSensorColor
DefenseTargeting.UpdateTurretAimCFrame = updateTurretAimCFrame
DefenseTargeting.FindCharacterModelFromPart = findCharacterModelFromPart
DefenseTargeting.CanDefenseHitPlayer = canDefenseHitPlayer
DefenseTargeting.CollectCandidateTargets = collectCandidateTargets
DefenseTargeting.HasLineOfSight = hasLineOfSight
DefenseTargeting.IsSegmentClear = isSegmentClear
DefenseTargeting.IsCharacterInvulnerable = isCharacterInvulnerable
DefenseTargeting.ApplyDamageToTarget = applyDamageToTarget
DefenseTargeting.ApplySlowToHumanoid = applySlowToHumanoid

return DefenseTargeting
