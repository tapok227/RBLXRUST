--!strict
-- Обработчики Remote контейнеров (взять/положить/закрыть) и проверка дистанции зрителей.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local LootState = require(ServerScriptService.Server.Services.Loot.LootState)
local LootPoi = require(ServerScriptService.Server.Services.Loot.LootPoi)

type LootServiceApi = LootState.LootServiceApi

local containers = LootState.Containers
local openContainerByPlayer = LootState.OpenContainerByPlayer
local hasAnySlots = LootState.HasAnySlots
local addItemToSlots = LootState.AddItemToSlots
local computeAvailableCapacity = LootState.ComputeAvailableCapacity
local getAliveCharacterRoot = LootState.GetAliveCharacterRoot
local notifyContainerViewers = LootState.NotifyContainerViewers
local canPlayerAccessContainer = LootState.CanPlayerAccessContainer
local depletePoiContainer = LootPoi.DepletePoiContainer

-- API LootService приходит через Bind (прямой require дал бы цикл).
local LootService: LootServiceApi = nil :: any

local LootRemotes = {}

function LootRemotes.Bind(service: LootServiceApi)
	LootService = service
end

local function onCloseContainer(player: Player, containerIdAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.CloseContainer) then
		return
	end
	if containerIdAny ~= nil and not SecurityService.IsValidString(containerIdAny, 1, 64) then
		return
	end
	LootService.CloseContainerForPlayer(player, false)
end

local function onLootTakeSlot(player: Player, containerIdAny: any, containerSlotAny: any, targetPlayerSlotAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.LootTakeSlot) then
		return
	end
	if not SecurityService.IsValidString(containerIdAny, 1, 64) then
		return
	end
	if not SecurityService.IsValidInteger(containerSlotAny, 1, Types.INVENTORY_SIZE) then
		return
	end
	local containerSlot = containerSlotAny :: number

	local targetPlayerSlot: number? = nil
	if targetPlayerSlotAny ~= nil then
		if not SecurityService.IsValidInteger(targetPlayerSlotAny, 1, Types.INVENTORY_SIZE) then
			return
		end
		targetPlayerSlot = targetPlayerSlotAny :: number
	end

	if DataService.IsTeleporting(player) or SecurityService.IsTransactionLocked(player) then
		return
	end
	if DataService.GetData(player) == nil then
		return
	end

	local hrp = getAliveCharacterRoot(player)
	if not hrp then
		return
	end

	local containerId = containerIdAny :: string
	if openContainerByPlayer[player] ~= containerId then
		return
	end

	local container = containers[containerId]
	if container == nil or container.Depleted or container.Locked or not container.PrimaryPart.Parent then
		return
	end

	if not canPlayerAccessContainer(player, container) then
		return
	end

	if containerSlot > container.MaxSlots then
		return
	end

	if
		(hrp.Position - container.PrimaryPart.Position).Magnitude
		> Types.MAX_LOOT_DISTANCE + Types.PING_DISTANCE_TOLERANCE
	then
		return
	end

	SecurityService.RunLocked(player, "LootTakeSlot", function()
		if
			containers[containerId] ~= container
			or container.Depleted
			or container.Locked
			or not container.PrimaryPart.Parent
			or openContainerByPlayer[player] ~= containerId
			or DataService.GetData(player) == nil
		then
			return
		end

		local innerHrp = getAliveCharacterRoot(player)
		if
			not innerHrp
			or (innerHrp.Position - container.PrimaryPart.Position).Magnitude
				> Types.MAX_LOOT_DISTANCE + Types.PING_DISTANCE_TOLERANCE
		then
			return
		end

		container.Locked = true
		local ok, err = pcall(function()
			local slot = container.Slots[containerSlot]
			if slot == nil or slot.Count <= 0 then
				return
			end

			local takenId = slot.Id
			local takenCount = slot.Count
			container.Slots[containerSlot] = nil

			local remainder: number
			if targetPlayerSlot ~= nil then
				remainder = InventoryService.AddItemToSlot(player, takenId, takenCount, targetPlayerSlot)
			else
				remainder = InventoryService.AddItem(player, takenId, takenCount)
			end

			if remainder > 0 then
				container.Slots[containerSlot] = {
					Id = takenId,
					Count = remainder,
				}
			end

			if remainder >= takenCount then
				return
			end

			if container.OnChanged then
				container.OnChanged(container.Slots)
			end

			if not hasAnySlots(container.Slots, container.MaxSlots) then
				if container.Kind == "Storage" then
					notifyContainerViewers(container)
				elseif container.Kind == "POI" and container.RespawnTime > 0 and container.TableId ~= nil then
					depletePoiContainer(container)
				else
					LootService.DestroyContainer(container.ContainerId)
				end
			else
				notifyContainerViewers(container)
			end
		end)
		container.Locked = false
		if not ok then
			error(err)
		end
	end)
end

local function onContainerDepositSlot(
	player: Player,
	containerIdAny: any,
	playerSlotAny: any,
	targetContainerSlotAny: any
)
	if not SecurityService.CheckRateLimit(player, Net.Events.ContainerDepositSlot) then
		return
	end
	if not SecurityService.IsValidString(containerIdAny, 1, 64) then
		return
	end
	if not SecurityService.IsValidInteger(playerSlotAny, 1, Types.INVENTORY_SIZE) then
		return
	end
	local playerSlotIndex = playerSlotAny :: number

	if DataService.IsTeleporting(player) or SecurityService.IsTransactionLocked(player) then
		return
	end
	if DataService.GetData(player) == nil then
		return
	end

	local hrp = getAliveCharacterRoot(player)
	if not hrp then
		return
	end

	local containerId = containerIdAny :: string
	if openContainerByPlayer[player] ~= containerId then
		return
	end

	local container = containers[containerId]
	if
		container == nil
		or container.Depleted
		or container.Locked
		or not container.PrimaryPart.Parent
		or not container.AllowDeposit
	then
		return
	end

	if not canPlayerAccessContainer(player, container) then
		return
	end

	local targetContainerSlot: number? = nil
	if targetContainerSlotAny ~= nil then
		if not SecurityService.IsValidInteger(targetContainerSlotAny, 1, container.MaxSlots) then
			return
		end
		targetContainerSlot = targetContainerSlotAny :: number
	end

	if
		(hrp.Position - container.PrimaryPart.Position).Magnitude
		> Types.MAX_LOOT_DISTANCE + Types.PING_DISTANCE_TOLERANCE
	then
		return
	end

	SecurityService.RunLocked(player, "ContainerDepositSlot", function()
		if
			containers[containerId] ~= container
			or container.Depleted
			or container.Locked
			or not container.PrimaryPart.Parent
			or not container.AllowDeposit
			or openContainerByPlayer[player] ~= containerId
			or DataService.GetData(player) == nil
		then
			return
		end

		local innerHrp = getAliveCharacterRoot(player)
		if
			not innerHrp
			or (innerHrp.Position - container.PrimaryPart.Position).Magnitude
				> Types.MAX_LOOT_DISTANCE + Types.PING_DISTANCE_TOLERANCE
		then
			return
		end

		container.Locked = true
		local ok, err = pcall(function()
			local playerSlot = InventoryService.GetSlot(player, playerSlotIndex)
			if playerSlot == nil or playerSlot.Count <= 0 then
				return
			end

			local itemId = playerSlot.Id
			local itemCount = playerSlot.Count
			local itemConfig = Items[itemId]
			if not itemConfig then
				return
			end

			local availableCapacity = computeAvailableCapacity(
				container.Slots,
				container.MaxSlots,
				itemId,
				itemConfig.MaxStack,
				targetContainerSlot
			)
			local toDeposit = math.min(itemCount, availableCapacity)
			if toDeposit <= 0 then
				return
			end

			if not InventoryService.ConsumeSlot(player, playerSlotIndex, toDeposit) then
				return
			end

			if targetContainerSlot ~= nil then
				local existing = container.Slots[targetContainerSlot]
				if existing == nil then
					container.Slots[targetContainerSlot] = {
						Id = itemId,
						Count = toDeposit,
					}
				else
					existing.Count += toDeposit
				end
			else
				local leftover = addItemToSlots(container.Slots, container.MaxSlots, itemId, toDeposit)
				if leftover > 0 then
					InventoryService.AddItemToSlot(player, itemId, leftover, playerSlotIndex)
				end
			end

			if container.OnChanged then
				container.OnChanged(container.Slots)
			end

			notifyContainerViewers(container)
		end)
		container.Locked = false
		if not ok then
			error(err)
		end
	end)
end

local function stepViewerDistanceCheck()
	if next(openContainerByPlayer) == nil then
		return
	end
	local toClose: { Player } = {}
	for player, openId in openContainerByPlayer do
		local container = containers[openId]
		local hrp = getAliveCharacterRoot(player)
		if
			container == nil
			or container.Depleted
			or not container.PrimaryPart.Parent
			or not hrp
			or (hrp.Position - container.PrimaryPart.Position).Magnitude > (Types.MAX_LOOT_DISTANCE + 2)
		then
			table.insert(toClose, player)
		end
	end

	for _, player in toClose do
		LootService.CloseContainerForPlayer(player, true)
	end
end

LootRemotes.OnCloseContainer = onCloseContainer
LootRemotes.OnLootTakeSlot = onLootTakeSlot
LootRemotes.OnContainerDepositSlot = onContainerDepositSlot
LootRemotes.StepViewerDistanceCheck = stepViewerDistanceCheck

return LootRemotes
