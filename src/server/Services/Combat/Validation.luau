--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Shared.configs.Weapons)
local Ballistics = require(ReplicatedStorage.Shared.Ballistics)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)

type WeaponConfig = Types.WeaponConfig

local cachedLootFolder: Instance? = nil

local Validation = {}

local function getWeaponForPlayer(player: Player): (string, WeaponConfig)
	local equipped = InventoryService.GetEquippedItem(player)
	if equipped ~= nil and equipped.Id ~= "FISTS" then
		local cfg = Weapons[equipped.Id]
		if cfg ~= nil then
			return equipped.Id, cfg
		end
	end
	return "fists", Weapons.FISTS
end

local function findTargetCharacter(inst: Instance): (Model?, Humanoid?)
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

local function findBuildPieceUid(inst: Instance): string?
	local folder = Workspace:FindFirstChild("PlayerBaseStructures")
	if folder == nil or not inst:IsDescendantOf(folder) then
		return nil
	end
	local current: Instance? = inst
	while current ~= nil and current.Parent ~= folder do
		current = current.Parent
	end
	if current ~= nil and current:IsA("Model") then
		local uid = current:GetAttribute("BuildUid")
		if typeof(uid) == "string" and #uid > 0 then
			return uid
		end
	end
	return nil
end

local function findRaidPieceUid(inst: Instance): string?
	local folder = Workspace:FindFirstChild("RaidTargetStructures")
	if folder == nil or not inst:IsDescendantOf(folder) then
		return nil
	end
	local current: Instance? = inst
	while current ~= nil and current.Parent ~= folder do
		current = current.Parent
	end
	if current ~= nil and current:IsA("Model") then
		local uid = current:GetAttribute("RaidPieceUid")
		if typeof(uid) == "string" and #uid > 0 then
			return uid
		end
	end
	return nil
end

local function resolveDamageMultiplier(
	weapon: WeaponConfig,
	hitPart: BasePart,
	overrideHeadMult: number?
): (number, boolean)
	local zone, mult = Ballistics.ResolveHitZoneMultiplier(hitPart, overrideHeadMult or weapon.HeadshotMultiplier)
	return mult, zone == "Head"
end

local function getLootFolder(): Instance?
	if cachedLootFolder == nil or cachedLootFolder.Parent == nil then
		cachedLootFolder = Workspace:FindFirstChild("LootContainers")
	end
	return cachedLootFolder
end

local function buildServerExcludeList(attackerCharacter: Model): { Instance }
	local excludeList: { Instance } = { attackerCharacter }
	local lootFolder = getLootFolder()
	if lootFolder ~= nil then
		table.insert(excludeList, lootFolder)
	end
	return excludeList
end

local function performServerRaycast(
	origin: Vector3,
	unitDir: Vector3,
	range: number,
	attackerCharacter: Model,
	blockOnSmoke: boolean?
): (RaycastResult?, boolean, Vector3)
	return Ballistics.CastHitscan(
		origin,
		unitDir,
		range,
		buildServerExcludeList(attackerCharacter),
		blockOnSmoke == true
	)
end

local function hasClearLineToTarget(
	origin: Vector3,
	targetPoint: Vector3,
	maxRange: number,
	attackerCharacter: Model,
	targetModel: Model
): RaycastResult?
	local delta = targetPoint - origin
	local dist = delta.Magnitude
	if dist <= 0.01 or dist > maxRange then
		return nil
	end

	local unitDir = delta / dist
	local hit = performServerRaycast(origin, unitDir, math.min(maxRange, dist + 0.5), attackerCharacter)
	if hit == nil then
		return nil
	end
	if hit.Instance:IsDescendantOf(targetModel) and (hit.Position - origin).Magnitude <= maxRange then
		return hit
	end
	return nil
end

local function validateAttackOrigin(character: Model, hrp: BasePart, requestedOrigin: Vector3): Vector3
	local head = character:FindFirstChild("Head")
	local basePos = if head and head:IsA("BasePart") then head.Position else (hrp.Position + Vector3.new(0, 1.5, 0))
	local delta = requestedOrigin - basePos
	if delta.Magnitude <= 0.1 then
		return requestedOrigin
	end

	local excludeList: { Instance } = { character }
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeList

	for _ = 1, 4 do
		local result = Workspace:Raycast(basePos, delta, params)
		if result == nil then
			return requestedOrigin
		end
		if result.Instance.CanCollide == false and not result.Instance:IsA("Terrain") then
			table.insert(excludeList, result.Instance)
			params.FilterDescendantsInstances = excludeList
		else
			return basePos
		end
	end

	return basePos
end

Validation.GetWeaponForPlayer = getWeaponForPlayer
Validation.FindTargetCharacter = findTargetCharacter
Validation.FindBuildPieceUid = findBuildPieceUid
Validation.FindRaidPieceUid = findRaidPieceUid
Validation.ResolveDamageMultiplier = resolveDamageMultiplier
Validation.GetLootFolder = getLootFolder
Validation.BuildServerExcludeList = buildServerExcludeList
Validation.PerformServerRaycast = performServerRaycast
Validation.HasClearLineToTarget = hasClearLineToTarget
Validation.ValidateAttackOrigin = validateAttackOrigin

return Validation
