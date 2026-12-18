--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local Validation = require(ServerScriptService.Server.Services.Combat.Validation)

local findTargetCharacter = Validation.FindTargetCharacter
local hasClearLineToTarget = Validation.HasClearLineToTarget
local performServerRaycast = Validation.PerformServerRaycast

local Melee = {}

local function collectMeleeCandidateModels(attackerCharacter: Model): { Model }
	local list: { Model } = {}
	local seen: { [Model]: boolean } = {}

	local function tryAdd(inst: Instance?)
		if inst == nil or not inst:IsA("Model") or inst == attackerCharacter or seen[inst] then
			return
		end
		local hum = inst:FindFirstChildOfClass("Humanoid")
		if hum ~= nil and hum.Health > 0 then
			seen[inst] = true
			table.insert(list, inst)
		end
	end

	for _, plr in Players:GetPlayers() do
		tryAdd(plr.Character)
	end

	local folderNames = { "ActiveNPCs", "TestDummies" }
	for _, folderName in folderNames do
		local folder = Workspace:FindFirstChild(folderName)
		if folder ~= nil then
			for _, child in folder:GetChildren() do
				tryAdd(child)
			end
		end
	end

	local qaArena = Workspace:FindFirstChild("QA_TestArena")
	local sector5 = if qaArena then qaArena:FindFirstChild("Sector5_CombatRange") else nil
	if sector5 ~= nil then
		for _, subName in { "BowRangeTargets", "CombatHitboxRange" } do
			local subFolder = sector5:FindFirstChild(subName)
			if subFolder ~= nil then
				for _, child in subFolder:GetChildren() do
					tryAdd(child)
				end
			end
		end
	end

	return list
end

local function performServerMeleeSweep(
	origin: Vector3,
	unitDir: Vector3,
	range: number,
	coneHalfAngleDeg: number,
	attackerCharacter: Model
): RaycastResult?
	local directHit = performServerRaycast(origin, unitDir, range, attackerCharacter)
	if directHit ~= nil then
		local directModel, directHum = findTargetCharacter(directHit.Instance)
		if directModel ~= nil and directHum ~= nil and directModel ~= attackerCharacter and directHum.Health > 0 then
			return directHit
		end
	end

	local maxAllowedRange = range + Types.PING_DISTANCE_TOLERANCE
	local bestHit: RaycastResult? = nil
	local bestAngle = coneHalfAngleDeg + 0.01
	local bestDist = maxAllowedRange + 0.01

	local probeNames = { "Head", "UpperTorso", "Torso", "HumanoidRootPart", "LowerTorso", "Body" }
	for _, candidate in collectMeleeCandidateModels(attackerCharacter) do
		local root = candidate:FindFirstChild("HumanoidRootPart") or candidate.PrimaryPart
		if root ~= nil and root:IsA("BasePart") then
			local broadDist = (root.Position - origin).Magnitude
			if broadDist <= maxAllowedRange + 3.0 then
				for _, partName in probeNames do
					local part = candidate:FindFirstChild(partName)
					if part ~= nil and part:IsA("BasePart") then
						local toPart = part.Position - origin
						local partDist = toPart.Magnitude
						if partDist > 0.05 and partDist <= maxAllowedRange + 2.0 then
							local angleDeg = math.deg(math.acos(math.clamp(unitDir:Dot(toPart / partDist), -1, 1)))
							if angleDeg <= coneHalfAngleDeg then
								local clearHit = hasClearLineToTarget(
									origin,
									part.Position,
									maxAllowedRange,
									attackerCharacter,
									candidate
								)
								if clearHit ~= nil then
									local hitDist = (clearHit.Position - origin).Magnitude
									if
										angleDeg < bestAngle - 0.5
										or (math.abs(angleDeg - bestAngle) <= 0.5 and hitDist < bestDist)
									then
										bestAngle = angleDeg
										bestDist = hitDist
										bestHit = clearHit
									end
									break
								end
							end
						end
					end
				end
			end
		end
	end

	return bestHit or directHit
end

Melee.PerformServerMeleeSweep = performServerMeleeSweep

return Melee
