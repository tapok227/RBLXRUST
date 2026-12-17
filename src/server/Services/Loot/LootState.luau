--!strict
-- Типы, общие таблицы контейнеров и хелперы слотов/зрителей.
-- Таблицы (Containers, OpenContainerByPlayer) используются по ссылке — только мутировать.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)

type Inventory = Types.Inventory
type Slot = Types.Slot
type LootContainerState = Types.LootContainerState
type LootDropEntry = Types.LootDropEntry

export type PartSnapshot = {
	Part: BasePart,
	OriginalTransparency: number,
	OriginalCanCollide: boolean,
	OriginalCanQuery: boolean,
}

type ContainerKind = "POI" | "Temporary" | "Storage"

export type ServerContainer = {
	ContainerId: string,
	Kind: ContainerKind,
	Title: string,
	OwnerName: string,
	TableId: string?,
	RespawnTime: number,
	ExpiresAt: number,
	Depleted: boolean,
	Locked: boolean,
	MaxSlots: number,
	AllowDeposit: boolean,
	OwnerUserId: number?,
	OnChanged: ((slots: Inventory) -> ())?,
	Model: Model,
	PrimaryPart: BasePart,
	Prompt: ProximityPrompt?,
	Parts: { PartSnapshot },
	Slots: Inventory,
	Viewers: { [Player]: boolean },
	RespawnToken: number,
	PromptConn: RBXScriptConnection?,
	ExpireThread: thread?,
}

local DEPLETED_TRANSPARENCY = 0.75
local VIEWER_CHECK_INTERVAL = 1.0

local containers: { [string]: ServerContainer } = {}
local openContainerByPlayer: { [Player]: string } = {}

local function isValidPositiveNumber(val: any): boolean
	return typeof(val) == "number" and val == val and val > 0 and val < math.huge
end

local function hasAnySlots(inv: Inventory, maxSlots: number?): boolean
	local limit = maxSlots or Types.INVENTORY_SIZE
	for i = 1, limit do
		local slot = inv[i]
		if slot ~= nil and slot.Count > 0 then
			return true
		end
	end
	return false
end

local function cloneInventory(inv: Inventory, maxSlots: number?): Inventory
	local limit = maxSlots or Types.INVENTORY_SIZE
	local copy: Inventory = {}
	for i = 1, limit do
		local slot = inv[i]
		if slot ~= nil and slot.Count > 0 then
			copy[i] = {
				Id = slot.Id,
				Count = slot.Count,
			}
		end
	end
	return copy
end

local function serializeSlotsForNet(slots: Inventory, maxSlots: number?): { [string]: Slot }
	local limit = maxSlots or Types.INVENTORY_SIZE
	local raw: { [string]: Slot } = {}
	for i = 1, limit do
		local slot = slots[i]
		if slot ~= nil and slot.Count > 0 then
			raw[tostring(i)] = {
				Id = slot.Id,
				Count = slot.Count,
			}
		end
	end
	return raw
end

local function addItemToSlots(slots: Inventory, maxSlots: number, itemId: string, count: number): number
	local itemConfig = Items[itemId]
	if not itemConfig or count <= 0 then
		return count
	end

	local maxStack = itemConfig.MaxStack
	local remaining = count

	for i = 1, maxSlots do
		if remaining <= 0 then
			break
		end
		local slot = slots[i]
		if slot ~= nil and slot.Id == itemId and slot.Count < maxStack then
			local canAdd = math.min(remaining, maxStack - slot.Count)
			if canAdd > 0 then
				slot.Count += canAdd
				remaining -= canAdd
			end
		end
	end

	for i = 1, maxSlots do
		if remaining <= 0 then
			break
		end
		if slots[i] == nil then
			local toAdd = math.min(remaining, maxStack)
			slots[i] = {
				Id = itemId,
				Count = toAdd,
			}
			remaining -= toAdd
		end
	end

	return remaining
end

local function addLootToSlots(slots: Inventory, itemId: string, count: number)
	addItemToSlots(slots, Types.INVENTORY_SIZE, itemId, count)
end

local function computeAvailableCapacity(
	slots: Inventory,
	maxSlots: number,
	itemId: string,
	maxStack: number,
	targetSlot: number?
): number
	if targetSlot ~= nil then
		local existing = slots[targetSlot]
		if existing == nil then
			return maxStack
		elseif existing.Id == itemId and existing.Count < maxStack then
			return maxStack - existing.Count
		end
		return 0
	end

	local capacity = 0
	for i = 1, maxSlots do
		local slot = slots[i]
		if slot == nil then
			capacity += maxStack
		elseif slot.Id == itemId and slot.Count < maxStack then
			capacity += (maxStack - slot.Count)
		end
	end
	return capacity
end

local function getAliveCharacterRoot(player: Player): BasePart?
	local _, hrp = SecurityService.GetAliveCharacterRoot(player)
	return hrp
end

local function closeAllViewers(container: ServerContainer)
	local viewersToNotify: { Player } = {}
	for viewer in container.Viewers do
		table.insert(viewersToNotify, viewer)
	end
	table.clear(container.Viewers)

	local closeEvent = Net.GetEvent(Net.Events.CloseContainer)
	for _, viewer in viewersToNotify do
		if openContainerByPlayer[viewer] == container.ContainerId then
			openContainerByPlayer[viewer] = nil
		end
		SecurityService.ClearActiveContainer(viewer, container.ContainerId)
		if viewer.Parent == Players then
			closeEvent:FireClient(viewer, container.ContainerId)
		end
	end
end

local function notifyContainerViewers(container: ServerContainer)
	local payload = serializeSlotsForNet(container.Slots, container.MaxSlots)
	local openEvent = Net.GetEvent(Net.Events.OpenContainer)

	local staleViewers: { Player } = {}
	for viewer in container.Viewers do
		if viewer.Parent == Players then
			openEvent:FireClient(
				viewer,
				container.ContainerId,
				container.Title,
				payload,
				container.MaxSlots,
				container.AllowDeposit
			)
		else
			table.insert(staleViewers, viewer)
		end
	end

	for _, stale in staleViewers do
		container.Viewers[stale] = nil
		if openContainerByPlayer[stale] == container.ContainerId then
			openContainerByPlayer[stale] = nil
		end
	end
end

local function openContainerInternal(player: Player, container: ServerContainer)
	local prevContainerId = openContainerByPlayer[player]
	if prevContainerId ~= nil and prevContainerId ~= container.ContainerId then
		local prevContainer = containers[prevContainerId]
		if prevContainer ~= nil then
			prevContainer.Viewers[player] = nil
		end
	end

	openContainerByPlayer[player] = container.ContainerId
	container.Viewers[player] = true
	SecurityService.SetActiveContainer(player, container.ContainerId, container.PrimaryPart)

	Net.GetEvent(Net.Events.OpenContainer):FireClient(
		player,
		container.ContainerId,
		container.Title,
		serializeSlotsForNet(container.Slots, container.MaxSlots),
		container.MaxSlots,
		container.AllowDeposit
	)
end

local function collectPartSnapshots(model: Model): { PartSnapshot }
	local parts: { PartSnapshot } = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, {
				Part = descendant,
				OriginalTransparency = descendant.Transparency,
				OriginalCanCollide = descendant.CanCollide,
				OriginalCanQuery = descendant.CanQuery,
			})
		end
	end
	return parts
end

local function cleanupContainerHandles(container: ServerContainer)
	if container.PromptConn ~= nil then
		container.PromptConn:Disconnect()
		container.PromptConn = nil
	end
	if
		container.ExpireThread ~= nil
		and container.ExpireThread ~= coroutine.running()
		and coroutine.status(container.ExpireThread) == "suspended"
	then
		pcall(task.cancel, container.ExpireThread)
	end
	container.ExpireThread = nil
end

local function canPlayerAccessContainer(player: Player, container: ServerContainer): boolean
	if container.OwnerUserId ~= nil and player.UserId ~= container.OwnerUserId then
		return false
	end
	return true
end

export type LootServiceApi = {
	RollLootTable: (tableId: string, mapTierOverride: number?) -> Inventory,
	OpenContainerForPlayer: (player: Player, containerId: string) -> boolean,
	CloseContainerForPlayer: (player: Player, notifyClient: boolean) -> (),
	DestroyContainer: (containerId: string) -> (),
}

local LootState = {}

LootState.DEPLETED_TRANSPARENCY = DEPLETED_TRANSPARENCY
LootState.VIEWER_CHECK_INTERVAL = VIEWER_CHECK_INTERVAL
LootState.Containers = containers
LootState.OpenContainerByPlayer = openContainerByPlayer

LootState.IsValidPositiveNumber = isValidPositiveNumber
LootState.HasAnySlots = hasAnySlots
LootState.CloneInventory = cloneInventory
LootState.AddItemToSlots = addItemToSlots
LootState.AddLootToSlots = addLootToSlots
LootState.ComputeAvailableCapacity = computeAvailableCapacity
LootState.GetAliveCharacterRoot = getAliveCharacterRoot
LootState.CloseAllViewers = closeAllViewers
LootState.NotifyContainerViewers = notifyContainerViewers
LootState.OpenContainerInternal = openContainerInternal
LootState.CollectPartSnapshots = collectPartSnapshots
LootState.CleanupContainerHandles = cleanupContainerHandles
LootState.CanPlayerAccessContainer = canPlayerAccessContainer

return LootState
