--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local LootTables = require(ReplicatedStorage.Shared.configs.LootTables)
local Net = require(ReplicatedStorage.Shared.Net)
local DataService = require(ServerScriptService.Server.Services.DataService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local LootState = require(ServerScriptService.Server.Services.Loot.LootState)
local LootPoi = require(ServerScriptService.Server.Services.Loot.LootPoi)
local LootRemotes = require(ServerScriptService.Server.Services.Loot.LootRemotes)

type Inventory = Types.Inventory
type LootContainerState = Types.LootContainerState
type LootDropEntry = Types.LootDropEntry
type ServerContainer = LootState.ServerContainer

local VIEWER_CHECK_INTERVAL = LootState.VIEWER_CHECK_INTERVAL
local containers = LootState.Containers
local openContainerByPlayer = LootState.OpenContainerByPlayer
local cloneInventory = LootState.CloneInventory
local addItemToSlots = LootState.AddItemToSlots
local addLootToSlots = LootState.AddLootToSlots
local getAliveCharacterRoot = LootState.GetAliveCharacterRoot
local closeAllViewers = LootState.CloseAllViewers
local notifyContainerViewers = LootState.NotifyContainerViewers
local openContainerInternal = LootState.OpenContainerInternal
local collectPartSnapshots = LootState.CollectPartSnapshots
local cleanupContainerHandles = LootState.CleanupContainerHandles
local canPlayerAccessContainer = LootState.CanPlayerAccessContainer
local bindPrompt = LootPoi.BindPrompt
local scanPoiFolder = LootPoi.ScanPoiFolder
local onCloseContainer = LootRemotes.OnCloseContainer
local onLootTakeSlot = LootRemotes.OnLootTakeSlot
local onContainerDepositSlot = LootRemotes.OnContainerDepositSlot
local stepViewerDistanceCheck = LootRemotes.StepViewerDistanceCheck

local nextTempId = 0
local nextStorageId = 0
local rng = Random.new()
local isInitialized = false

local LootService = {}

function LootService.RollLootTable(tableId: string, mapTierOverride: number?): Inventory
	local slots: Inventory = {}
	if typeof(tableId) ~= "string" then
		return slots
	end

	local config = LootTables[tableId]
	if not config then
		warn(string.format('[LootService] Unknown loot table "%s"', tableId))
		return slots
	end

	local validEntries: { LootDropEntry } = {}
	local totalWeight = 0
	for _, entry in config.Items do
		if entry.Weight > 0 and Items[entry.Id] ~= nil then
			totalWeight += entry.Weight
			table.insert(validEntries, entry)
		end
	end

	if totalWeight <= 0 or #validEntries == 0 then
		return slots
	end

	local rawTier = if typeof(mapTierOverride) == "number" then mapTierOverride else Workspace:GetAttribute("MapTier")
	local mapTier = if typeof(rawTier) == "number" then math.clamp(math.floor(rawTier), 1, 3) else 1
	local scaleMap = Config.MapLootScaling :: { [number]: number }
	local scale = scaleMap[mapTier] or 1.0

	for _ = 1, config.Rolls do
		local target = rng:NextNumber(0, totalWeight)
		local cumulative = 0
		local chosen = validEntries[#validEntries]
		for _, entry in validEntries do
			cumulative += entry.Weight
			if target <= cumulative then
				chosen = entry
				break
			end
		end

		local minCount = math.min(chosen.MinCount, chosen.MaxCount)
		local maxCount = math.max(chosen.MinCount, chosen.MaxCount)
		local rolledCount = rng:NextInteger(minCount, maxCount)
		local itemCfg = Items[chosen.Id]
		if itemCfg ~= nil and itemCfg.Type == "Resource" and scale ~= 1.0 then
			rolledCount = math.max(1, math.floor(rolledCount * scale + 0.5))
		end
		addLootToSlots(slots, chosen.Id, rolledCount)
	end

	return slots
end

function LootService.RegisterSlotsContainer(
	model: Model,
	title: string,
	ownerName: string,
	slots: Inventory,
	lifeTime: number
): string
	local primaryPart = model.PrimaryPart
	if not primaryPart then
		warn(string.format('[LootService] Temporary container "%s" has no PrimaryPart', model.Name))
		return ""
	end

	nextTempId += 1
	local containerId = string.format("temp_%d", nextTempId)
	local expiresAt = if lifeTime > 0 then Workspace:GetServerTimeNow() + lifeTime else 0

	local prompt = primaryPart:FindFirstChildOfClass("ProximityPrompt")
	if not prompt then
		local found = model:FindFirstChildWhichIsA("ProximityPrompt", true)
		if found and found:IsA("ProximityPrompt") then
			prompt = found
		end
	end
	if not prompt then
		local created = Instance.new("ProximityPrompt")
		created.Name = "LootPrompt"
		created.ActionText = "Open Container"
		created.ObjectText = title
		created.HoldDuration = 0
		created.MaxActivationDistance = 12
		created.RequiresLineOfSight = false
		created.Parent = primaryPart
		prompt = created
	end

	local container: ServerContainer = {
		ContainerId = containerId,
		Kind = "Temporary",
		Title = title,
		OwnerName = ownerName,
		TableId = nil,
		RespawnTime = 0,
		ExpiresAt = expiresAt,
		Depleted = false,
		Locked = false,
		MaxSlots = Types.INVENTORY_SIZE,
		AllowDeposit = false,
		OwnerUserId = nil,
		OnChanged = nil,
		Model = model,
		PrimaryPart = primaryPart,
		Prompt = prompt,
		Parts = collectPartSnapshots(model),
		Slots = cloneInventory(slots, Types.INVENTORY_SIZE),
		Viewers = {},
		RespawnToken = 0,
		PromptConn = nil,
		ExpireThread = nil,
	}

	containers[containerId] = container
	model:SetAttribute("ContainerId", containerId)
	model:SetAttribute("OwnerName", ownerName)
	model:SetAttribute("ExpiresAt", expiresAt)
	model:SetAttribute("Depleted", false)

	if prompt then
		bindPrompt(container, prompt)
	end

	if lifeTime > 0 then
		container.ExpireThread = task.delay(lifeTime, function()
			container.ExpireThread = nil
			if containers[containerId] == container then
				LootService.DestroyContainer(containerId)
			end
		end)
	end

	return containerId
end

function LootService.SpawnTemporaryContainer(model: Model, title: string, tableId: string, lifeTime: number): string
	local slots = LootService.RollLootTable(tableId)
	return LootService.RegisterSlotsContainer(model, title, title, slots, lifeTime)
end

function LootService.RegisterStorageContainer(
	model: Model,
	title: string,
	ownerUserId: number?,
	maxSlots: number,
	initialSlots: Inventory,
	onChanged: ((slots: Inventory) -> ())?,
	allowDeposit: boolean?
): string
	local primaryPart = model.PrimaryPart
	if not primaryPart then
		warn(string.format('[LootService] Storage container "%s" has no PrimaryPart', model.Name))
		return ""
	end

	local canDeposit = if allowDeposit == nil then true else allowDeposit == true
	local effectiveMaxSlots = math.clamp(math.floor(maxSlots), 1, Types.INVENTORY_SIZE)
	local containerId: string
	repeat
		nextStorageId += 1
		containerId = string.format("storage_%d", nextStorageId)
	until containers[containerId] == nil

	local prompt = primaryPart:FindFirstChildOfClass("ProximityPrompt")
	if not prompt then
		local found = model:FindFirstChildWhichIsA("ProximityPrompt", true)
		if found and found:IsA("ProximityPrompt") then
			prompt = found
		end
	end
	if not prompt then
		local created = Instance.new("ProximityPrompt")
		created.Name = "StoragePrompt"
		created.ActionText = if canDeposit then "Open Storage" else "Loot Chest"
		created.ObjectText = title
		created.HoldDuration = 0
		created.MaxActivationDistance = 12
		created.RequiresLineOfSight = false
		created.Parent = primaryPart
		prompt = created
	end

	local container: ServerContainer = {
		ContainerId = containerId,
		Kind = "Storage",
		Title = title,
		OwnerName = title,
		TableId = nil,
		RespawnTime = 0,
		ExpiresAt = 0,
		Depleted = false,
		Locked = false,
		MaxSlots = effectiveMaxSlots,
		AllowDeposit = canDeposit,
		OwnerUserId = ownerUserId,
		OnChanged = onChanged,
		Model = model,
		PrimaryPart = primaryPart,
		Prompt = prompt,
		Parts = collectPartSnapshots(model),
		Slots = cloneInventory(initialSlots, effectiveMaxSlots),
		Viewers = {},
		RespawnToken = 0,
		PromptConn = nil,
		ExpireThread = nil,
	}

	containers[containerId] = container
	model:SetAttribute("ContainerId", containerId)
	if ownerUserId ~= nil then
		model:SetAttribute("OwnerUserId", ownerUserId)
	end
	model:SetAttribute("Depleted", false)

	if prompt then
		bindPrompt(container, prompt)
	end

	return containerId
end

function LootService.UnregisterContainer(containerId: string)
	local container = containers[containerId]
	if container == nil then
		return
	end
	containers[containerId] = nil
	cleanupContainerHandles(container)
	closeAllViewers(container)
end

function LootService.OpenContainerForPlayer(player: Player, containerId: string): boolean
	if typeof(containerId) ~= "string" or #containerId == 0 then
		return false
	end

	if DataService.IsTeleporting(player) or SecurityService.IsTransactionLocked(player) then
		return false
	end

	local container = containers[containerId]
	if container == nil or container.Depleted or not container.PrimaryPart.Parent then
		return false
	end

	if not canPlayerAccessContainer(player, container) then
		return false
	end

	if DataService.GetData(player) == nil then
		return false
	end

	local hrp = getAliveCharacterRoot(player)
	if not hrp then
		return false
	end

	if (hrp.Position - container.PrimaryPart.Position).Magnitude > Types.MAX_LOOT_DISTANCE then
		return false
	end

	openContainerInternal(player, container)
	return true
end

function LootService.CloseContainerForPlayer(player: Player, notifyClient: boolean)
	local containerId = openContainerByPlayer[player]
	if containerId == nil then
		SecurityService.ClearActiveContainer(player, nil)
		return
	end
	openContainerByPlayer[player] = nil
	SecurityService.ClearActiveContainer(player, containerId)

	local container = containers[containerId]
	if container ~= nil then
		container.Viewers[player] = nil
	end

	if notifyClient and player.Parent == Players then
		Net.GetEvent(Net.Events.CloseContainer):FireClient(player, containerId)
	end
end

function LootService.DestroyContainer(containerId: string)
	local container = containers[containerId]
	if container == nil then
		return
	end
	containers[containerId] = nil
	cleanupContainerHandles(container)
	closeAllViewers(container)

	if container.Model.Parent then
		container.Model:Destroy()
	end
end

function LootService.GetContainerState(containerId: string): LootContainerState?
	local container = containers[containerId]
	if not container then
		return nil
	end
	return {
		ContainerId = container.ContainerId,
		OwnerName = container.OwnerName,
		Slots = cloneInventory(container.Slots, container.MaxSlots),
		ExpiresAt = container.ExpiresAt,
	}
end

function LootService.DepositToStorageContainer(containerId: string, itemId: string, count: number): number
	local container = containers[containerId]
	if container == nil or container.Kind ~= "Storage" or count <= 0 then
		return 0
	end
	local toAdd = math.floor(count)
	local leftover = addItemToSlots(container.Slots, container.MaxSlots, itemId, toAdd)
	local deposited = toAdd - leftover
	if deposited > 0 then
		if container.OnChanged then
			container.OnChanged(container.Slots)
		end
		notifyContainerViewers(container)
	end
	return deposited
end

function LootService.ClearContainerSlots(containerId: string)
	local container = containers[containerId]
	if container == nil then
		return
	end
	table.clear(container.Slots)
	if container.OnChanged then
		container.OnChanged(container.Slots)
	end
	notifyContainerViewers(container)
end

function LootService.IsContainerDepleted(containerId: string): boolean
	local container = containers[containerId]
	if not container then
		return false
	end
	return container.Depleted
end

function LootService.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	Net.InitServer()
	scanPoiFolder()

	Net.GetEvent(Net.Events.CloseContainer).OnServerEvent:Connect(onCloseContainer)
	Net.GetEvent(Net.Events.LootTakeSlot).OnServerEvent:Connect(onLootTakeSlot)
	Net.GetEvent(Net.Events.ContainerDepositSlot).OnServerEvent:Connect(onContainerDepositSlot)

	Players.PlayerRemoving:Connect(function(player: Player)
		LootService.CloseContainerForPlayer(player, false)
	end)

	task.spawn(function()
		while true do
			task.wait(VIEWER_CHECK_INTERVAL)
			stepViewerDistanceCheck()
		end
	end)
end

LootPoi.Bind(LootService)
LootRemotes.Bind(LootService)
return LootService
