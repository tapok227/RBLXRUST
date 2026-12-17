--!strict
-- Карточки предложений торговца и стартового набора.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Weapons = require(ReplicatedStorage.Shared.configs.Weapons)
local Net = require(ReplicatedStorage.Shared.Net)
local InventoryController = require(script.Parent.Parent.InventoryController)
local State = require(script.Parent.VendorState)

type Inventory = Types.Inventory
type VendorConfig = Types.VendorConfig

local COLOR_BUY_PILL = State.COLOR_BUY_PILL
local COLOR_SELL_PILL = State.COLOR_SELL_PILL
local COLOR_AFFORD = State.COLOR_AFFORD
local COLOR_MISSING = State.COLOR_MISSING
local COLOR_BTN_READY = State.COLOR_BTN_READY
local COLOR_BTN_DISABLED = State.COLOR_BTN_DISABLED
local offerCards = State.offerCards

local VendorCards = {}

local function countItemInInventory(inv: Inventory, itemId: string): number
	local total = 0
	for i = 1, Types.INVENTORY_SIZE do
		local slot = inv[i]
		if slot ~= nil and slot.Id == itemId then
			total += slot.Count
		end
	end
	return total
end

local function hasAnyWeaponLocal(inv: Inventory): boolean
	for i = 1, Types.INVENTORY_SIZE do
		local slot = inv[i]
		if slot ~= nil and slot.Count > 0 and slot.Id ~= "FISTS" and Weapons[slot.Id] ~= nil then
			return true
		end
	end
	return false
end

local function updateStarterKitCard()
	if
		not State.starterKitCard
		or not State.starterKitStatusLabel
		or not State.starterKitClaimBtn
		or not State.starterKitStroke
	then
		return
	end
	if State.activeVendorId ~= "quartermaster" then
		State.starterKitCard.Visible = false
		return
	end
	State.starterKitCard.Visible = true
	local inv = InventoryController.GetInventory()
	local armed = hasAnyWeaponLocal(inv)
	local localPlayer = Players.LocalPlayer
	local readyAtAttr = if localPlayer ~= nil then localPlayer:GetAttribute("StarterKitReadyAt") else nil
	local readyAt = if typeof(readyAtAttr) == "number" then readyAtAttr else 0
	local remaining = math.max(0, math.floor(readyAt - os.time()))

	if armed then
		State.starterKitStatusLabel.Text = "Already armed (requires no weapon in inventory)"
		State.starterKitStatusLabel.TextColor3 = COLOR_MISSING
		State.starterKitClaimBtn.Text = "Armed"
		State.starterKitClaimBtn.BackgroundColor3 = COLOR_BTN_DISABLED
		State.starterKitStroke.Color = Color3.fromRGB(68, 68, 80)
	elseif remaining > 0 then
		local mins = math.floor(remaining / 60)
		local secs = remaining % 60
		State.starterKitStatusLabel.Text = string.format("Cooldown: %02d:%02d", mins, secs)
		State.starterKitStatusLabel.TextColor3 = COLOR_MISSING
		State.starterKitClaimBtn.Text = string.format("%02d:%02d", mins, secs)
		State.starterKitClaimBtn.BackgroundColor3 = COLOR_BTN_DISABLED
		State.starterKitStroke.Color = Color3.fromRGB(68, 68, 80)
	else
		State.starterKitStatusLabel.Text = "Available now (Spear, Bow, 12 Arrows, 2 Bandages)"
		State.starterKitStatusLabel.TextColor3 = COLOR_AFFORD
		State.starterKitClaimBtn.Text = "CLAIM FREE"
		State.starterKitClaimBtn.BackgroundColor3 = COLOR_BTN_READY
		State.starterKitStroke.Color = Color3.fromRGB(85, 150, 95)
	end
end

local function refreshOffers()
	local inv = InventoryController.GetInventory()
	if State.scrapLabel then
		local scrapCount = countItemInInventory(inv, "scrap")
		State.scrapLabel.Text = string.format("Scrap: %d", scrapCount)
	end

	updateStarterKitCard()

	for _, cardUI in offerCards do
		local offer = cardUI.Offer
		local owned = countItemInInventory(inv, offer.GiveId)
		local giveCfg = Items[offer.GiveId]
		local giveName = if giveCfg then giveCfg.Name else offer.GiveId
		local canAffordOne = owned >= offer.GiveCount
		local canAffordFive = owned >= offer.GiveCount * 5

		cardUI.OwnedLabel.Text = string.format("Owned %s: %d", giveName, owned)
		cardUI.OwnedLabel.TextColor3 = if canAffordOne then COLOR_AFFORD else COLOR_MISSING
		cardUI.BuyOneButton.BackgroundColor3 = if canAffordOne then COLOR_BTN_READY else COLOR_BTN_DISABLED
		cardUI.CardStroke.Color = if canAffordOne then Color3.fromRGB(85, 150, 95) else Color3.fromRGB(68, 68, 80)

		if cardUI.BuyFiveButton then
			cardUI.BuyFiveButton.BackgroundColor3 = if canAffordFive then COLOR_BTN_READY else COLOR_BTN_DISABLED
		end
	end
end

local function clearOfferCards()
	table.clear(offerCards)
	if not State.offerListFrame then
		return
	end
	for _, child in State.offerListFrame:GetChildren() do
		if child:IsA("Frame") and child ~= State.starterKitCard then
			child:Destroy()
		end
	end
end

local function ensureStarterKitCard(parentList: ScrollingFrame)
	if State.starterKitCard ~= nil and State.starterKitCard.Parent == parentList then
		return
	end

	local card = Instance.new("Frame")
	card.Name = "StarterRecoveryKitCard"
	card.LayoutOrder = 0
	card.Size = UDim2.new(1, -8, 0, 62)
	card.BackgroundColor3 = Color3.fromRGB(28, 40, 34)
	card.BorderSizePixel = 0
	card.Visible = false
	card.Parent = parentList

	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 8)
	cardCorner.Parent = card

	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = Color3.fromRGB(85, 150, 95)
	cardStroke.Thickness = 1.2
	cardStroke.Parent = card

	local pill = Instance.new("TextLabel")
	pill.Name = "FreePill"
	pill.Position = UDim2.fromOffset(10, 8)
	pill.Size = UDim2.fromOffset(42, 18)
	pill.BackgroundColor3 = Color3.fromRGB(65, 165, 95)
	pill.BorderSizePixel = 0
	pill.Font = Enum.Font.GothamBold
	pill.TextSize = 10
	pill.TextColor3 = Color3.new(1, 1, 1)
	pill.Text = "FREE"
	pill.Parent = card

	local pillCorner = Instance.new("UICorner")
	pillCorner.CornerRadius = UDim.new(0, 4)
	pillCorner.Parent = pill

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Name = "KitTitleLabel"
	titleLbl.Position = UDim2.fromOffset(58, 7)
	titleLbl.Size = UDim2.new(1, -162, 0, 20)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBold
	titleLbl.TextSize = 12
	titleLbl.TextColor3 = Color3.fromRGB(240, 248, 242)
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.Text = "Starter Recovery Kit (Anti-Softlock)"
	titleLbl.Parent = card

	local statusLbl = Instance.new("TextLabel")
	statusLbl.Name = "KitStatusLabel"
	statusLbl.Position = UDim2.fromOffset(10, 32)
	statusLbl.Size = UDim2.new(1, -114, 0, 20)
	statusLbl.BackgroundTransparency = 1
	statusLbl.Font = Enum.Font.Gotham
	statusLbl.TextSize = 11
	statusLbl.TextColor3 = COLOR_AFFORD
	statusLbl.TextXAlignment = Enum.TextXAlignment.Left
	statusLbl.TextTruncate = Enum.TextTruncate.AtEnd
	statusLbl.Text = ""
	statusLbl.Parent = card

	local claimBtn = Instance.new("TextButton")
	claimBtn.Name = "ClaimKitButton"
	claimBtn.AnchorPoint = Vector2.new(1, 0.5)
	claimBtn.Position = UDim2.new(1, -10, 0.5, 0)
	claimBtn.Size = UDim2.fromOffset(92, 30)
	claimBtn.BackgroundColor3 = COLOR_BTN_READY
	claimBtn.BorderSizePixel = 0
	claimBtn.Font = Enum.Font.GothamBold
	claimBtn.TextSize = 11
	claimBtn.TextColor3 = Color3.new(1, 1, 1)
	claimBtn.Text = "CLAIM FREE"
	claimBtn.Parent = card

	local claimCorner = Instance.new("UICorner")
	claimCorner.CornerRadius = UDim.new(0, 6)
	claimCorner.Parent = claimBtn

	claimBtn.Activated:Connect(function()
		Net.GetEvent(Net.Events.VendorStarterKitRequest):FireServer()
	end)

	State.starterKitCard = card
	State.starterKitStatusLabel = statusLbl
	State.starterKitClaimBtn = claimBtn
	State.starterKitStroke = cardStroke
end

local function buildOfferCards(vendorCfg: VendorConfig)
	clearOfferCards()
	if not State.offerListFrame then
		return
	end
	ensureStarterKitCard(State.offerListFrame)
	updateStarterKitCard()

	for idx, offer in ipairs(vendorCfg.Offers) do
		local giveCfg = Items[offer.GiveId]
		local recCfg = Items[offer.ReceiveId]
		local giveName = if giveCfg then giveCfg.Name else offer.GiveId
		local recName = if recCfg then recCfg.Name else offer.ReceiveId
		local recMaxStack = if recCfg then recCfg.MaxStack else 1

		local card = Instance.new("Frame")
		card.Name = offer.OfferId
		card.LayoutOrder = idx
		card.Size = UDim2.new(1, -8, 0, 58)
		card.BackgroundColor3 = Color3.fromRGB(32, 33, 40)
		card.BorderSizePixel = 0
		card.Parent = State.offerListFrame

		local cardCorner = Instance.new("UICorner")
		cardCorner.CornerRadius = UDim.new(0, 8)
		cardCorner.Parent = card

		local cardStroke = Instance.new("UIStroke")
		cardStroke.Color = Color3.fromRGB(68, 68, 80)
		cardStroke.Thickness = 1
		cardStroke.Parent = card

		local pill = Instance.new("TextLabel")
		pill.Name = "ModePill"
		pill.Position = UDim2.fromOffset(10, 8)
		pill.Size = UDim2.fromOffset(42, 18)
		pill.BackgroundColor3 = if offer.Mode == "Sell" then COLOR_SELL_PILL else COLOR_BUY_PILL
		pill.BorderSizePixel = 0
		pill.Font = Enum.Font.GothamBold
		pill.TextSize = 10
		pill.TextColor3 = Color3.new(1, 1, 1)
		pill.Text = if offer.Mode == "Sell" then "SELL" else "BUY"
		pill.Parent = card

		local pillCorner = Instance.new("UICorner")
		pillCorner.CornerRadius = UDim.new(0, 4)
		pillCorner.Parent = pill

		local tradeLabel = Instance.new("TextLabel")
		tradeLabel.Name = "TradeLabel"
		tradeLabel.Position = UDim2.fromOffset(58, 7)
		tradeLabel.Size = UDim2.new(1, -170, 0, 20)
		tradeLabel.BackgroundTransparency = 1
		tradeLabel.Font = Enum.Font.GothamBold
		tradeLabel.TextSize = 12
		tradeLabel.TextColor3 = Color3.fromRGB(240, 242, 248)
		tradeLabel.TextXAlignment = Enum.TextXAlignment.Left
		tradeLabel.Text = string.format("%s x%d  ->  %s x%d", giveName, offer.GiveCount, recName, offer.ReceiveCount)
		tradeLabel.Parent = card

		local ownedLabel = Instance.new("TextLabel")
		ownedLabel.Name = "OwnedLabel"
		ownedLabel.Position = UDim2.fromOffset(10, 32)
		ownedLabel.Size = UDim2.new(1, -124, 0, 18)
		ownedLabel.BackgroundTransparency = 1
		ownedLabel.Font = Enum.Font.Gotham
		ownedLabel.TextSize = 11
		ownedLabel.TextColor3 = COLOR_MISSING
		ownedLabel.TextXAlignment = Enum.TextXAlignment.Left
		ownedLabel.Text = ""
		ownedLabel.Parent = card

		local btnOne = Instance.new("TextButton")
		btnOne.Name = "TradeOneButton"
		btnOne.AnchorPoint = Vector2.new(1, 0.5)
		btnOne.Position = UDim2.new(1, if recMaxStack > 1 then -58 else -10, 0.5, 0)
		btnOne.Size = UDim2.fromOffset(44, 28)
		btnOne.BackgroundColor3 = COLOR_BTN_READY
		btnOne.BorderSizePixel = 0
		btnOne.Font = Enum.Font.GothamBold
		btnOne.TextSize = 12
		btnOne.TextColor3 = Color3.new(1, 1, 1)
		btnOne.Text = "x1"
		btnOne.Parent = card

		local oneCorner = Instance.new("UICorner")
		oneCorner.CornerRadius = UDim.new(0, 6)
		oneCorner.Parent = btnOne

		btnOne.Activated:Connect(function()
			if State.activeVendorId then
				Net.GetEvent(Net.Events.VendorTradeRequest):FireServer(State.activeVendorId, offer.OfferId, 1)
			end
		end)

		local btnFive: TextButton? = nil
		if recMaxStack > 1 then
			local five = Instance.new("TextButton")
			five.Name = "TradeFiveButton"
			five.AnchorPoint = Vector2.new(1, 0.5)
			five.Position = UDim2.new(1, -10, 0.5, 0)
			five.Size = UDim2.fromOffset(44, 28)
			five.BackgroundColor3 = COLOR_BTN_READY
			five.BorderSizePixel = 0
			five.Font = Enum.Font.GothamBold
			five.TextSize = 12
			five.TextColor3 = Color3.new(1, 1, 1)
			five.Text = "x5"
			five.Parent = card

			local fiveCorner = Instance.new("UICorner")
			fiveCorner.CornerRadius = UDim.new(0, 6)
			fiveCorner.Parent = five

			five.Activated:Connect(function()
				if State.activeVendorId then
					Net.GetEvent(Net.Events.VendorTradeRequest):FireServer(State.activeVendorId, offer.OfferId, 5)
				end
			end)
			btnFive = five
		end

		table.insert(offerCards, {
			Offer = offer,
			OwnedLabel = ownedLabel,
			BuyOneButton = btnOne,
			BuyFiveButton = btnFive,
			CardStroke = cardStroke,
		})
	end
end

VendorCards.updateStarterKitCard = updateStarterKitCard
VendorCards.refreshOffers = refreshOffers
VendorCards.buildOfferCards = buildOfferCards

return VendorCards
