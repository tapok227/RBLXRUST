--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Consumables = require(ReplicatedStorage.Shared.configs.Consumables)
local Net = require(ReplicatedStorage.Shared.Net)
local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local Bleeding = require(ServerScriptService.Server.Services.Survival.Bleeding)
local Common = require(ServerScriptService.Server.Services.Survival.Common)
local Stamina = require(ServerScriptService.Server.Services.Survival.Stamina)

type PlayerData = Types.PlayerData

local syncPlayerAttributes = Common.SyncPlayerAttributes
local getAliveCharacterParts = Common.GetAliveCharacterParts

local nextConsumeTime: { [Player]: number } = {}

local ConsumableUse = {}

function ConsumableUse.ApplyConsumableEffects(
	player: Player,
	data: PlayerData,
	humanoid: Humanoid?,
	itemId: string,
	consumableConfig: Types.ConsumableConfig
)
	if itemId == "bandage" then
		Bleeding.ClearBleeding(player)
	end

	if humanoid ~= nil and consumableConfig.Health ~= 0 then
		local minHp = if CreativeService.IsCreative(player) then 1 else 0
		humanoid.Health = math.clamp(humanoid.Health + consumableConfig.Health, minHp, humanoid.MaxHealth)
		data.Stats.Health = humanoid.Health
	end

	data.Stats.Hunger = math.clamp(data.Stats.Hunger + consumableConfig.Hunger, 0, Types.MAX_HUNGER)
	data.Stats.Thirst = math.clamp(data.Stats.Thirst + consumableConfig.Thirst, 0, Types.MAX_THIRST)

	if consumableConfig.BuffDuration ~= nil and consumableConfig.BuffDuration > 0 then
		local nowUnix = os.time()
		local currentEnd = data.Stats.WellFedEndTime or 0
		local currentMult = if currentEnd > nowUnix then math.max(1.0, data.Stats.WellFedStaminaMult or 1.0) else 1.0
		local newBonus = math.max(1.0, consumableConfig.MaxStaminaBonus or 1.0)
		local newEnd = nowUnix + math.floor(consumableConfig.BuffDuration)
		data.Stats.WellFedEndTime = math.max(currentEnd, newEnd)
		data.Stats.WellFedStaminaMult = math.max(currentMult, newBonus)
	end

	if consumableConfig.Stamina ~= nil and consumableConfig.Stamina ~= 0 then
		Stamina.AddStamina(player, consumableConfig.Stamina)
	end
	syncPlayerAttributes(player, data.Stats)
end

local function onUseConsumable(player: Player, slotIndexAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.UseConsumable) then
		return
	end
	if not SecurityService.IsValidInteger(slotIndexAny, 1, Types.INVENTORY_SIZE) then
		return
	end
	local slotIndex = slotIndexAny :: number

	if DataService.IsTeleporting(player) or SecurityService.IsTransactionLocked(player) then
		return
	end
	if DataService.GetData(player) == nil then
		return
	end
	if SecurityService.GetAliveCharacterRoot(player) == nil then
		return
	end

	SecurityService.RunLocked(player, "UseConsumable", function()
		local data = DataService.GetData(player)
		if not data then
			return
		end

		local _, _, humanoid = getAliveCharacterParts(player)
		if not humanoid then
			return
		end

		local slot = InventoryService.GetSlot(player, slotIndex)
		if slot == nil or slot.Count <= 0 then
			return
		end

		local itemConfig = Items[slot.Id]
		local consumableConfig = Consumables[slot.Id]
		if not itemConfig or itemConfig.Type ~= "Consumable" or not consumableConfig then
			return
		end

		local now = os.clock()
		local readyAt = nextConsumeTime[player] or 0
		if now < readyAt then
			return
		end

		local itemId = slot.Id
		if not InventoryService.ConsumeSlot(player, slotIndex, 1) then
			return
		end

		nextConsumeTime[player] = now + consumableConfig.UseCooldown
		ConsumableUse.ApplyConsumableEffects(player, data, humanoid, itemId, consumableConfig)
	end)
end

function ConsumableUse.Forget(player: Player)
	nextConsumeTime[player] = nil
end

ConsumableUse.OnUseConsumable = onUseConsumable

return ConsumableUse
