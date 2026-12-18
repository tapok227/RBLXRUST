--!strict
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Weapons = require(ReplicatedStorage.Shared.configs.Weapons)
local Vendors = require(ReplicatedStorage.Shared.configs.Vendors)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseService = require(ServerScriptService.Server.Services.BaseService)
local BlueprintService = require(ServerScriptService.Server.Services.BlueprintService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local RecyclerService = require(ServerScriptService.Server.Services.RecyclerService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local VendorModels = require(ServerScriptService.Server.Services.Vendors.VendorModels)

local createPart = VendorModels.CreatePart
local createSignBoard = VendorModels.CreateSignBoard
local buildVendorNpc = VendorModels.BuildVendorNpc
local buildSafeRecyclerModel = VendorModels.BuildSafeRecyclerModel
local buildSafeResearchTableModel = VendorModels.BuildSafeResearchTableModel

type VendorId = Types.VendorId
type VendorOffer = Types.VendorOffer
type VendorConfig = Types.VendorConfig
type VendorTradeFeedback = Types.VendorTradeFeedback
type Ingredient = Types.Ingredient

type RegisteredNpc = {
	Key: string,
	VendorId: VendorId,
	Position: Vector3,
	Model: Model,
}

local dynamicHubModel: Model? = nil
local registeredNpcs: { [string]: RegisteredNpc } = {}
local isInitialized = false

local VendorService = {}

local function sendFeedback(player: Player, success: boolean, message: string, vendorId: string?, offerId: string?)
	if player.Parent ~= Players then
		return
	end
	local payload: VendorTradeFeedback = {
		Success = success,
		Message = message,
		VendorId = vendorId,
		OfferId = offerId,
	}
	Net.GetEvent(Net.Events.VendorTradeFeedback):FireClient(player, payload)
end

local function isRaidBlocked(player: Player): boolean
	if Workspace:GetAttribute("RaidServerMode") == true then
		return true
	end
	if player:GetAttribute("InRaid") == true then
		return true
	end
	return false
end

local function registerNpcModel(key: string, vendorId: VendorId, model: Model)
	local primary = model.PrimaryPart
	if not primary then
		return
	end

	registeredNpcs[key] = {
		Key = key,
		VendorId = vendorId,
		Position = primary.Position,
		Model = model,
	}

	local vendorCfg = Vendors.Get(vendorId)
	local prompt = primary:FindFirstChild("VendorPrompt")
	if not (prompt and prompt:IsA("ProximityPrompt")) then
		local existingPrompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
		if existingPrompt then
			prompt = existingPrompt
		else
			local newPrompt = Instance.new("ProximityPrompt")
			newPrompt.Name = "VendorPrompt"
			newPrompt.ActionText = "Trade"
			newPrompt.ObjectText = if vendorCfg then vendorCfg.Name else vendorId
			newPrompt.HoldDuration = 0
			newPrompt.MaxActivationDistance = 10
			newPrompt.RequiresLineOfSight = false
			newPrompt.Parent = primary
			prompt = newPrompt
		end
	end

	if prompt and prompt:IsA("ProximityPrompt") and prompt:GetAttribute("VendorPromptBound") ~= true then
		prompt:SetAttribute("VendorPromptBound", true)
		prompt.Triggered:Connect(function(triggerPlayer: Player)
			if isRaidBlocked(triggerPlayer) then
				return
			end
			if DataService.IsTeleporting(triggerPlayer) or SecurityService.IsTeleportLocked(triggerPlayer) then
				return
			end
			local maxDist = Config.VendorHub.InteractDistance + Types.PING_DISTANCE_TOLERANCE
			if not SecurityService.IsWithinDistance(triggerPlayer, primary.Position, maxDist) then
				return
			end
			Net.GetEvent(Net.Events.VendorOpen):FireClient(triggerPlayer, vendorId, primary.Position)
		end)
	end
end

function VendorService.DespawnBaseVendorHub()
	RecyclerService.UnregisterRecycler("base_safe_recycler")
	BlueprintService.UnregisterResearchTable("base_safe_research_table")
	for key, _ in registeredNpcs do
		if string.sub(key, 1, 5) == "base_" then
			registeredNpcs[key] = nil
		end
	end
	if dynamicHubModel ~= nil then
		dynamicHubModel:Destroy()
		dynamicHubModel = nil
	end
	local stale = Workspace:FindFirstChild("VendorHubZone")
	if stale ~= nil and stale:GetAttribute("IsDynamicVendorHub") == true then
		stale:Destroy()
	end
end

function VendorService.SpawnBaseVendorHub()
	if not BaseService.IsBaseMode() or Workspace:GetAttribute("RaidServerMode") == true then
		VendorService.DespawnBaseVendorHub()
		return
	end

	VendorService.DespawnBaseVendorHub()

	local origin = Config.VendorHub.Origin
	local zoneSize = Config.VendorHub.ZoneSize
	local baseCF = CFrame.new(origin)

	local hubModel = Instance.new("Model")
	hubModel.Name = "VendorHubZone"
	hubModel:SetAttribute("IsDynamicVendorHub", true)
	hubModel:SetAttribute("NoBuild", true)
	CollectionService:AddTag(hubModel, "NoBuild")
	CollectionService:AddTag(hubModel, "VendorHubZone")

	local pad = createPart(
		hubModel,
		"VendorHubPad",
		Vector3.new(zoneSize.X, 1.0, zoneSize.Z),
		baseCF * CFrame.new(0, -0.5, 0),
		Enum.Material.Concrete,
		Color3.fromRGB(72, 76, 84),
		true
	)
	hubModel.PrimaryPart = pad

	local noBuildVolume = createPart(
		hubModel,
		"NoBuildVolume",
		zoneSize,
		baseCF * CFrame.new(0, zoneSize.Y * 0.5 - 1.0, 0),
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(80, 180, 120),
		false
	)
	noBuildVolume.Transparency = 1
	noBuildVolume.CanQuery = true

	-- Perimeter curbs
	local halfX = zoneSize.X * 0.5
	local halfZ = zoneSize.Z * 0.5
	createPart(
		hubModel,
		"Curb_North",
		Vector3.new(zoneSize.X, 0.8, 1.0),
		baseCF * CFrame.new(0, 0.4, -halfZ + 0.5),
		Enum.Material.Metal,
		Color3.fromRGB(64, 150, 96),
		true
	)
	createPart(
		hubModel,
		"Curb_West",
		Vector3.new(1.0, 0.8, zoneSize.Z),
		baseCF * CFrame.new(-halfX + 0.5, 0.4, 0),
		Enum.Material.Metal,
		Color3.fromRGB(64, 150, 96),
		true
	)
	createPart(
		hubModel,
		"Curb_East",
		Vector3.new(1.0, 0.8, zoneSize.Z),
		baseCF * CFrame.new(halfX - 0.5, 0.4, 0),
		Enum.Material.Metal,
		Color3.fromRGB(64, 150, 96),
		true
	)

	createSignBoard(
		hubModel,
		"HubSign",
		baseCF * CFrame.new(0, 0, halfZ - 2.0),
		"SAFE VENDOR HUB (NO BUILD)",
		Color3.fromRGB(80, 200, 125)
	)

	local stallOffsets = { -12, 0, 12 }
	for idx, vendorId in Vendors.Order do
		local vendorCfg = Vendors.ById[vendorId]
		if vendorCfg then
			local offsetX = stallOffsets[idx] or 0
			local stallCF = baseCF * CFrame.new(offsetX, 0, -4)
			local npcModel = buildVendorNpc(vendorCfg, stallCF, hubModel)
			registerNpcModel(string.format("base_%s", vendorId), vendorId, npcModel)
		end
	end

	local safeRecyclerModel = buildSafeRecyclerModel(baseCF * CFrame.new(-15, 0, 7), hubModel)
	RecyclerService.RegisterRecycler(safeRecyclerModel, "base_safe_recycler", Config.Recycler.SafeEfficiency)

	local safeResearchModel = buildSafeResearchTableModel(baseCF * CFrame.new(15, 0, 7), hubModel)
	BlueprintService.RegisterResearchTable("base_safe_research_table", safeResearchModel, nil)

	hubModel.Parent = Workspace
	dynamicHubModel = hubModel
end

function VendorService.BindStaticVendorHub(container: Instance)
	for _, desc in container:GetDescendants() do
		local hubModel = dynamicHubModel
		if desc:IsA("Model") and (hubModel == nil or not desc:IsDescendantOf(hubModel)) then
			local vendorIdAttr = desc:GetAttribute("VendorId")
			local vendorCfg = Vendors.Get(vendorIdAttr)
			if vendorCfg and desc.PrimaryPart ~= nil then
				local key = string.format("static_%s", desc:GetFullName())
				registerNpcModel(key, vendorCfg.Id, desc)
			end
		end
	end
end

local function findOffer(vendorCfg: VendorConfig, offerId: string): VendorOffer?
	for _, offer in vendorCfg.Offers do
		if offer.OfferId == offerId then
			return offer
		end
	end
	return nil
end

local function isPlayerNearVendor(player: Player, vendorId: VendorId): boolean
	local maxDist = Config.VendorHub.InteractDistance + Types.PING_DISTANCE_TOLERANCE
	for key, npc in registeredNpcs do
		if npc.Model.Parent == nil then
			registeredNpcs[key] = nil
		elseif npc.VendorId == vendorId then
			local pos = if npc.Model.PrimaryPart then npc.Model.PrimaryPart.Position else npc.Position
			if SecurityService.IsWithinDistance(player, pos, maxDist) then
				return true
			end
		end
	end
	return false
end

local function onVendorTradeRequest(player: Player, vendorIdAny: any, offerIdAny: any, quantityAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.VendorTradeRequest) then
		return
	end
	if
		DataService.IsTeleporting(player)
		or SecurityService.IsTeleportLocked(player)
		or SecurityService.IsTransactionLocked(player)
		or isRaidBlocked(player)
	then
		return
	end
	if
		not SecurityService.IsValidString(vendorIdAny, 1, 32) or not SecurityService.IsValidString(offerIdAny, 1, 64)
	then
		return
	end

	local vendorCfg = Vendors.Get(vendorIdAny)
	if not vendorCfg then
		return
	end
	local offer = findOffer(vendorCfg, offerIdAny :: string)
	if not offer then
		return
	end

	local quantity = 1
	if quantityAny ~= nil then
		if not SecurityService.IsValidInteger(quantityAny, 1, Config.VendorHub.MaxTradeQuantity) then
			return
		end
		quantity = math.floor(quantityAny :: number)
	end

	if DataService.GetData(player) == nil or SecurityService.GetAliveCharacterRoot(player) == nil then
		return
	end

	if not isPlayerNearVendor(player, vendorCfg.Id) then
		sendFeedback(player, false, "Move closer to the vendor", vendorCfg.Id, offer.OfferId)
		return
	end

	SecurityService.RunLocked(player, "VendorTrade", function()
		if DataService.GetData(player) == nil or SecurityService.GetAliveCharacterRoot(player) == nil then
			return
		end
		if isRaidBlocked(player) or not isPlayerNearVendor(player, vendorCfg.Id) then
			sendFeedback(player, false, "Trade unavailable here", vendorCfg.Id, offer.OfferId)
			return
		end

		local totalGive = offer.GiveCount * quantity
		local totalReceive = offer.ReceiveCount * quantity
		local giveBatch: { Types.ItemBatchEntry } = {
			{ Id = offer.GiveId, Count = totalGive },
		}
		local costIngredients: { Ingredient } = {
			{ Id = offer.GiveId, Count = totalGive },
		}

		if not InventoryService.HasItems(player, giveBatch) then
			local giveCfg = Items[offer.GiveId]
			local giveName = if giveCfg then giveCfg.Name else offer.GiveId
			sendFeedback(player, false, string.format("Need %d %s", totalGive, giveName), vendorCfg.Id, offer.OfferId)
			return
		end

		if not InventoryService.CanCraftTransaction(player, costIngredients, offer.ReceiveId, totalReceive) then
			sendFeedback(player, false, "Inventory is full", vendorCfg.Id, offer.OfferId)
			return
		end

		if not InventoryService.RemoveItems(player, giveBatch) then
			sendFeedback(player, false, "Failed to remove items", vendorCfg.Id, offer.OfferId)
			return
		end

		local remainder = InventoryService.AddItem(player, offer.ReceiveId, totalReceive)
		if remainder > 0 then
			local addedCount = totalReceive - remainder
			if addedCount > 0 then
				InventoryService.RemoveItem(player, offer.ReceiveId, addedCount)
			end
			InventoryService.AddItem(player, offer.GiveId, totalGive)
			sendFeedback(player, false, "Inventory is full", vendorCfg.Id, offer.OfferId)
			return
		end

		local recCfg = Items[offer.ReceiveId]
		local recName = if recCfg then recCfg.Name else offer.ReceiveId
		sendFeedback(player, true, string.format("Received %s x%d", recName, totalReceive), vendorCfg.Id, offer.OfferId)
	end)
end

local function hasAnyWeaponInInventory(data: Types.PlayerData): boolean
	for i = 1, Types.INVENTORY_SIZE do
		local slot = data.Inventory[i]
		if slot ~= nil and slot.Count > 0 and slot.Id ~= "FISTS" and Weapons[slot.Id] ~= nil then
			return true
		end
	end
	return false
end

local function syncStarterKitAttribute(player: Player, data: Types.PlayerData)
	if player.Parent ~= Players then
		return
	end
	local lastClaim = data.LastStarterKitAt or 0
	local readyAt = if lastClaim > 0 then lastClaim + Config.VendorHub.StarterKitCooldown else 0
	if player:GetAttribute("StarterKitReadyAt") ~= readyAt then
		player:SetAttribute("StarterKitReadyAt", readyAt)
	end
end

local function onStarterKitRequest(player: Player)
	if not SecurityService.CheckRateLimit(player, Net.Events.VendorStarterKitRequest) then
		return
	end
	if
		DataService.IsTeleporting(player)
		or SecurityService.IsTeleportLocked(player)
		or SecurityService.IsTransactionLocked(player)
		or isRaidBlocked(player)
	then
		return
	end
	if DataService.GetData(player) == nil or SecurityService.GetAliveCharacterRoot(player) == nil then
		return
	end
	if not isPlayerNearVendor(player, "quartermaster") then
		sendFeedback(player, false, "Move closer to the Quartermaster", "quartermaster", "starter_recovery_kit")
		return
	end

	SecurityService.RunLocked(player, "VendorStarterKit", function()
		local data = DataService.GetData(player)
		if data == nil or SecurityService.GetAliveCharacterRoot(player) == nil then
			return
		end
		if isRaidBlocked(player) or not isPlayerNearVendor(player, "quartermaster") then
			sendFeedback(player, false, "Starter Kit unavailable here", "quartermaster", "starter_recovery_kit")
			return
		end

		if hasAnyWeaponInInventory(data) then
			sendFeedback(
				player,
				false,
				"Starter Recovery Kit is only for unarmed players (no weapon in inventory)",
				"quartermaster",
				"starter_recovery_kit"
			)
			return
		end

		local nowUnix = os.time()
		local lastClaim = data.LastStarterKitAt or 0
		local readyAt = if lastClaim > 0 then lastClaim + Config.VendorHub.StarterKitCooldown else 0
		if nowUnix < readyAt then
			local rem = readyAt - nowUnix
			local mins = math.floor(rem / 60)
			local secs = rem % 60
			sendFeedback(
				player,
				false,
				string.format("Starter Kit on cooldown: %02d:%02d", mins, secs),
				"quartermaster",
				"starter_recovery_kit"
			)
			syncStarterKitAttribute(player, data)
			return
		end

		local kitItems = Config.VendorHub.StarterKitItems :: { Types.ItemBatchEntry }
		if not InventoryService.CanAddItems(player, kitItems) then
			sendFeedback(
				player,
				false,
				"Need free inventory slots for Starter Kit",
				"quartermaster",
				"starter_recovery_kit"
			)
			return
		end

		InventoryService.AddItems(player, kitItems)
		data.LastStarterKitAt = nowUnix
		syncStarterKitAttribute(player, data)
		sendFeedback(
			player,
			true,
			"Claimed Starter Recovery Kit (Spear, Bow, 12 Arrows, 2 Bandages)",
			"quartermaster",
			"starter_recovery_kit"
		)
	end)
end

local function refreshBaseVendorHub()
	if BaseService.IsBaseMode() and Workspace:GetAttribute("RaidServerMode") ~= true then
		VendorService.SpawnBaseVendorHub()
	else
		VendorService.DespawnBaseVendorHub()
	end
end

function VendorService.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	Net.InitServer()
	Net.GetEvent(Net.Events.VendorTradeRequest).OnServerEvent:Connect(onVendorTradeRequest)
	Net.GetEvent(Net.Events.VendorStarterKitRequest).OnServerEvent:Connect(onStarterKitRequest)

	DataService.OnDataLoaded(function(player: Player, data: Types.PlayerData)
		syncStarterKitAttribute(player, data)
	end)

	local qaArena = Workspace:FindFirstChild("QA_TestArena")
	if qaArena then
		VendorService.BindStaticVendorHub(qaArena)
	end
	local staticHub = Workspace:FindFirstChild("VendorHubZone")
	if staticHub and staticHub:GetAttribute("IsDynamicVendorHub") ~= true then
		VendorService.BindStaticVendorHub(staticHub)
	end

	refreshBaseVendorHub()

	Workspace:GetAttributeChangedSignal("RaidServerMode"):Connect(refreshBaseVendorHub)
	if RunService:IsStudio() then
		Workspace:GetAttributeChangedSignal("ForceBaseMode"):Connect(refreshBaseVendorHub)
	end
end

return VendorService
