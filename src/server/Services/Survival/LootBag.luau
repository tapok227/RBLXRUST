--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local LootService = require(ServerScriptService.Server.Services.LootService)

type Inventory = Types.Inventory

local nextBagId = 0

local LootBag = {}

local function hasAnySlots(inv: Inventory): boolean
	for i = 1, Types.INVENTORY_SIZE do
		local slot = inv[i]
		if slot ~= nil and slot.Count > 0 then
			return true
		end
	end
	return false
end

local function getOrCreateLootFolder(): Folder
	local existing = Workspace:FindFirstChild("LootContainers")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "LootContainers"
	folder.Parent = Workspace
	return folder
end

local function findDropPosition(deathPosition: Vector3, ignoreCharacter: Model?, lootFolder: Folder): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local excludeList: { Instance } = { lootFolder }
	if ignoreCharacter then
		table.insert(excludeList, ignoreCharacter)
	end
	params.FilterDescendantsInstances = excludeList

	local origin = deathPosition + Vector3.new(0, 2, 0)
	local result = Workspace:Raycast(origin, Vector3.new(0, -50, 0), params)
	if result then
		return result.Position + Vector3.new(0, 0.7, 0)
	end
	return deathPosition + Vector3.new(0, 0.7, 0)
end

local function spawnLootContainer(ownerName: string, deathPosition: Vector3, slots: Inventory, ignoreCharacter: Model?)
	if not hasAnySlots(slots) then
		return
	end

	local lootFolder = getOrCreateLootFolder()
	nextBagId += 1
	local bagPos = findDropPosition(deathPosition, ignoreCharacter, lootFolder)
	local title = string.format("%s's Backpack", ownerName)

	local model = Instance.new("Model")
	model.Name = string.format("LootBag_%d", nextBagId)

	local body = Instance.new("Part")
	body.Name = "BagBody"
	body.Size = Vector3.new(2.2, 1.4, 1.6)
	body.CFrame = CFrame.new(bagPos)
	body.Anchored = true
	body.CanCollide = false
	body.Color = Color3.fromRGB(115, 82, 52)
	body.Material = Enum.Material.Fabric
	body.Parent = model

	local flap = Instance.new("Part")
	flap.Name = "BagFlap"
	flap.Size = Vector3.new(2.25, 0.35, 1.4)
	flap.CFrame = CFrame.new(bagPos + Vector3.new(0, 0.7, 0))
	flap.Anchored = true
	flap.CanCollide = false
	flap.Color = Color3.fromRGB(88, 60, 38)
	flap.Material = Enum.Material.Fabric
	flap.Parent = model

	local strap = Instance.new("Part")
	strap.Name = "BagStrap"
	strap.Size = Vector3.new(0.45, 0.5, 0.2)
	strap.CFrame = CFrame.new(bagPos + Vector3.new(0, 0.35, 0.78))
	strap.Anchored = true
	strap.CanCollide = false
	strap.Color = Color3.fromRGB(205, 175, 95)
	strap.Material = Enum.Material.Metal
	strap.Parent = model

	model.PrimaryPart = body

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LootPrompt"
	prompt.ActionText = "Loot Body"
	prompt.ObjectText = title
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = body

	model.Parent = lootFolder
	LootService.RegisterSlotsContainer(model, title, ownerName, slots, Types.LOOT_CONTAINER_LIFETIME)
end

LootBag.HasAnySlots = hasAnySlots
LootBag.GetOrCreateLootFolder = getOrCreateLootFolder
LootBag.SpawnLootContainer = spawnLootContainer

return LootBag
