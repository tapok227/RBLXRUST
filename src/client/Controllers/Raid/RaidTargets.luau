--!strict
-- Список целей рейда: строки целей, фильтр по тиру, кнопки обновления, форматирование стоимости.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local InventoryController = require(script.Parent.Parent.InventoryController)
local State = require(script.Parent.RaidState)

type RaidTargetInfo = Types.RaidTargetInfo
type RaidControllerApi = State.RaidControllerApi

local TIER_LABELS = State.TIER_LABELS
local cachedTargets = State.cachedTargets
local tierFilterButtons = State.tierFilterButtons

local RaidTargets = {}

-- API RaidController приходит через Bind (прямой require дал бы цикл).
local RaidController: RaidControllerApi = nil :: any

function RaidTargets.Bind(controller: RaidControllerApi)
	RaidController = controller
end

local function getLocalBaseTier(): number
	local localPlayer = Players.LocalPlayer
	local attr = if localPlayer ~= nil then localPlayer:GetAttribute("BaseTier") else nil
	return if typeof(attr) == "number" then math.floor(attr) else 0
end

local function formatCostMap(costMap: { [string]: number }?): string
	if costMap == nil then
		return "Free"
	end
	local parts: { string } = {}
	for itemId, amount in costMap do
		if amount > 0 then
			local cfg = Items[itemId]
			table.insert(parts, string.format("%d %s", amount, if cfg ~= nil then cfg.Name else itemId))
		end
	end
	table.sort(parts)
	if #parts == 0 then
		return "Free"
	end
	return table.concat(parts, ", ")
end

local function countOwnedItem(itemId: string): number
	local inv = InventoryController.GetInventory()
	local total = 0
	for i = 1, Types.INVENTORY_SIZE do
		local slot = inv[i]
		if slot ~= nil and slot.Id == itemId then
			total += slot.Count
		end
	end
	return total
end

local function canAffordCostMap(costMap: { [string]: number }?): boolean
	if costMap == nil then
		return true
	end
	for itemId, required in costMap do
		if required > 0 and countOwnedItem(itemId) < required then
			return false
		end
	end
	return true
end

local function formatTimeMMSS(totalSeconds: number): string
	local clamped = math.max(0, math.floor(totalSeconds + 0.5))
	local minutes = math.floor(clamped / 60)
	local seconds = clamped % 60
	return string.format("%02d:%02d", minutes, seconds)
end

local function clearTargetRows()
	if not State.targetListContainer then
		return
	end
	for _, child in State.targetListContainer:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
end

local function createTargetRow(target: RaidTargetInfo)
	if not State.targetListContainer then
		return
	end

	local targetTier = math.clamp(target.BaseTier or 1, 1, 3)
	local playerTier = getLocalBaseTier()
	local tierUnlocked = playerTier >= targetTier
	local affordable = canAffordCostMap(target.LaunchCost)
	local canLaunch = tierUnlocked and affordable

	local row = Instance.new("Frame")
	row.Name = string.format("Target_%d", target.UserId)
	row.Size = UDim2.new(1, -8, 0, 102)
	row.BackgroundColor3 = Color3.fromRGB(34, 34, 42)
	row.BorderSizePixel = 0
	row.Parent = State.targetListContainer

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = row

	local stroke = Instance.new("UIStroke")
	stroke.Color = if tierUnlocked then Color3.fromRGB(78, 86, 104) else Color3.fromRGB(125, 58, 58)
	stroke.Thickness = 1
	stroke.Parent = row

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "TargetName"
	nameLabel.Position = UDim2.fromOffset(12, 6)
	nameLabel.Size = UDim2.new(1, -156, 0, 20)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextSize = 14
	nameLabel.TextColor3 = Color3.fromRGB(240, 240, 245)
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	local tagText = if target.IsPreset then "[Intel] " else "[Player] "
	nameLabel.Text =
		string.format("%s%s  |  Tier %d (%d blocks)", tagText, target.DisplayName, targetTier, target.PieceCount)
	nameLabel.Parent = row

	local matName = if target.DominantTier ~= nil
		then (TIER_LABELS[target.DominantTier] or target.DominantTier)
		else "Mixed"
	local usedDef = target.UsedDefenseCapacity or 0
	local maxDef = target.MaxDefenseCapacity or 60
	local turrets = target.TurretCount or 0
	local traps = target.TrapCount or 0

	local intelLabel = Instance.new("TextLabel")
	intelLabel.Name = "IntelSummary"
	intelLabel.Position = UDim2.fromOffset(12, 27)
	intelLabel.Size = UDim2.new(1, -156, 0, 18)
	intelLabel.BackgroundTransparency = 1
	intelLabel.Font = Enum.Font.GothamMedium
	intelLabel.TextSize = 11
	intelLabel.TextColor3 = Color3.fromRGB(165, 215, 245)
	intelLabel.TextXAlignment = Enum.TextXAlignment.Left
	intelLabel.TextTruncate = Enum.TextTruncate.AtEnd
	intelLabel.Text = string.format(
		"Walls: %s  |  Defense: %d/%d  |  Turrets: %d  Traps: %d",
		matName,
		usedDef,
		maxDef,
		turrets,
		traps
	)
	intelLabel.Parent = row

	local lootLabel = Instance.new("TextLabel")
	lootLabel.Name = "LootInfo"
	lootLabel.Position = UDim2.fromOffset(12, 47)
	lootLabel.Size = UDim2.new(1, -156, 0, 16)
	lootLabel.BackgroundTransparency = 1
	lootLabel.Font = Enum.Font.Gotham
	lootLabel.TextSize = 11
	lootLabel.TextColor3 = Color3.fromRGB(235, 185, 110)
	lootLabel.TextXAlignment = Enum.TextXAlignment.Left
	lootLabel.TextTruncate = Enum.TextTruncate.AtEnd
	lootLabel.Text = string.format("Loot Intel: %s", target.LootCategory or target.RewardLabel or "Base Loot")
	lootLabel.Parent = row

	local costLabel = Instance.new("TextLabel")
	costLabel.Name = "CostInfo"
	costLabel.Position = UDim2.fromOffset(12, 68)
	costLabel.Size = UDim2.new(1, -156, 0, 18)
	costLabel.BackgroundTransparency = 1
	costLabel.Font = Enum.Font.GothamBold
	costLabel.TextSize = 11
	costLabel.TextColor3 = if affordable then Color3.fromRGB(140, 225, 155) else Color3.fromRGB(235, 115, 115)
	costLabel.TextXAlignment = Enum.TextXAlignment.Left
	costLabel.TextTruncate = Enum.TextTruncate.AtEnd
	costLabel.Text = string.format("Launch Cost: %s", formatCostMap(target.LaunchCost))
	costLabel.Parent = row

	local launchBtn = Instance.new("TextButton")
	launchBtn.Name = "LaunchButton"
	launchBtn.AnchorPoint = Vector2.new(1, 0.5)
	launchBtn.Position = UDim2.new(1, -10, 0.5, 0)
	launchBtn.Size = UDim2.fromOffset(128, 38)
	launchBtn.BackgroundColor3 = if canLaunch then Color3.fromRGB(175, 48, 48) else Color3.fromRGB(72, 66, 74)
	launchBtn.BorderSizePixel = 0
	launchBtn.Font = Enum.Font.GothamBold
	launchBtn.TextSize = 12
	launchBtn.TextColor3 = Color3.new(1, 1, 1)
	launchBtn.AutoButtonColor = canLaunch
	launchBtn.Text = if not tierUnlocked
		then string.format("Need Base T%d", targetTier)
		elseif not affordable then "Need Resources"
		else "Launch Raid"
	launchBtn.Parent = row

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 6)
	btnCorner.Parent = launchBtn

	launchBtn.MouseButton1Click:Connect(function()
		if not tierUnlocked then
			if State.selectStatusLabel then
				State.selectStatusLabel.Text =
					string.format("Locked: Base Tier %d required (yours: Tier %d)", targetTier, playerTier)
			end
			return
		end
		RaidController.CloseTargetList()
		Net.GetEvent(Net.Events.StartRaidRequest):FireServer(target.UserId)
	end)
end

local function updateRefreshButtonsVisual()
	local nowUnix = os.time()
	local freeRem = math.max(0, math.floor(State.currentFreeRefreshAt - nowUnix))
	if State.freeRefreshButton then
		if freeRem <= 0 then
			State.freeRefreshButton.Text = "Free Reroll"
			State.freeRefreshButton.BackgroundColor3 = Color3.fromRGB(52, 125, 76)
		else
			State.freeRefreshButton.Text = string.format("Free %02d:%02d", math.floor(freeRem / 60), freeRem % 60)
			State.freeRefreshButton.BackgroundColor3 = Color3.fromRGB(52, 54, 66)
		end
	end
	if State.paidRefreshButton then
		local ownedScrap = countOwnedItem("scrap")
		local canPay = ownedScrap >= State.currentRefreshCostScrap
		State.paidRefreshButton.Text = string.format("Reroll (%d Scrap)", State.currentRefreshCostScrap)
		State.paidRefreshButton.BackgroundColor3 = if canPay
			then Color3.fromRGB(165, 115, 42)
			else Color3.fromRGB(64, 60, 66)
	end
end

local function refreshTargetListUi()
	clearTargetRows()
	if State.playerTierBadgeLabel then
		State.playerTierBadgeLabel.Text = string.format("Your Base: Tier %d", getLocalBaseTier())
	end
	for tierIdx, btn in tierFilterButtons do
		local active = (State.selectedTierFilter == tierIdx)
		btn.BackgroundColor3 = if active then Color3.fromRGB(175, 55, 55) else Color3.fromRGB(48, 50, 60)
	end
	updateRefreshButtonsVisual()

	local filtered: { RaidTargetInfo } = {}
	for _, target in cachedTargets do
		local tTier = math.clamp(target.BaseTier or 1, 1, 3)
		if tTier == State.selectedTierFilter then
			table.insert(filtered, target)
		end
	end

	if #filtered == 0 then
		if State.selectStatusLabel then
			State.selectStatusLabel.Text = "No raidable bases available for selected tier."
		end
		return
	end

	if State.selectStatusLabel then
		State.selectStatusLabel.Text =
			string.format("Scouted Tier %d Intel (%d / 3 cards):", State.selectedTierFilter, #filtered)
	end
	for _, target in filtered do
		createTargetRow(target)
	end
end

RaidTargets.getLocalBaseTier = getLocalBaseTier
RaidTargets.formatCostMap = formatCostMap
RaidTargets.formatTimeMMSS = formatTimeMMSS
RaidTargets.clearTargetRows = clearTargetRows
RaidTargets.updateRefreshButtonsVisual = updateRefreshButtonsVisual
RaidTargets.refreshTargetListUi = refreshTargetListUi

return RaidTargets
