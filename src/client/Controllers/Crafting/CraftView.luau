--!strict
-- Обновление окна крафта: фильтры, карточки рецептов, панель активного крафта.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Recipes = require(ReplicatedStorage.Shared.configs.Recipes)
local InventoryController = require(script.Parent.Parent.InventoryController)
local BlueprintController = require(script.Parent.Parent.BlueprintController)
local State = require(script.Parent.CraftState)

type Inventory = Types.Inventory
type RecipeConfig = Types.RecipeConfig

local TIER_COLORS = State.TIER_COLORS
local COLOR_AFFORDABLE = State.COLOR_AFFORDABLE
local COLOR_MISSING = State.COLOR_MISSING
local COLOR_BTN_READY = State.COLOR_BTN_READY
local COLOR_BTN_DISABLED = State.COLOR_BTN_DISABLED
local COLOR_FILTER_ACTIVE = State.COLOR_FILTER_ACTIVE
local COLOR_FILTER_IDLE = State.COLOR_FILTER_IDLE
local COLOR_TIER_OK = State.COLOR_TIER_OK
local COLOR_TIER_LOCKED = State.COLOR_TIER_LOCKED
local COLOR_STROKE_READY = State.COLOR_STROKE_READY
local COLOR_STROKE_IDLE = State.COLOR_STROKE_IDLE
local COLOR_STROKE_LOCKED = State.COLOR_STROKE_LOCKED
local filterButtons = State.filterButtons
local recipeCards = State.recipeCards

local CraftView = {}

local function getSortedRecipes(): { RecipeConfig }
	local list: { RecipeConfig } = {}
	for _, recipe in Recipes do
		table.insert(list, recipe)
	end
	table.sort(list, function(a: RecipeConfig, b: RecipeConfig): boolean
		if a.RequiredWorkbench ~= b.RequiredWorkbench then
			return a.RequiredWorkbench < b.RequiredWorkbench
		end
		return a.Id < b.Id
	end)
	return list
end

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

local function matchesFilter(recipe: RecipeConfig, tierMet: boolean): boolean
	if State.activeFilter == "All" then
		return true
	elseif State.activeFilter == "Available" then
		return tierMet
	elseif State.activeFilter == "T0" then
		return recipe.RequiredWorkbench == 0
	elseif State.activeFilter == "T1" then
		return recipe.RequiredWorkbench == 1
	elseif State.activeFilter == "T2" then
		return recipe.RequiredWorkbench == 2
	elseif State.activeFilter == "T3" then
		return recipe.RequiredWorkbench == 3
	end
	return true
end

local function refreshFilterButtons()
	for key, btn in filterButtons do
		btn.BackgroundColor3 = if key == State.activeFilter then COLOR_FILTER_ACTIVE else COLOR_FILTER_IDLE
	end
end

local function refreshWorkbenchHud()
	if State.hudBadgeFrame and State.hudBadgeLabel and State.hudBadgeAccent and State.hudBadgeStroke then
		if State.currentWorkbenchTier >= 1 then
			local tierColor = TIER_COLORS[State.currentWorkbenchTier] or TIER_COLORS[1]
			State.hudBadgeLabel.Text = string.format("Workbench Level %d", State.currentWorkbenchTier)
			State.hudBadgeLabel.TextColor3 = tierColor
			State.hudBadgeAccent.BackgroundColor3 = tierColor
			State.hudBadgeStroke.Color = tierColor
			State.hudBadgeFrame.Visible = true
		else
			State.hudBadgeFrame.Visible = false
		end
	end

	if State.headerTierBadge then
		if State.currentWorkbenchTier >= 1 then
			local tierColor = TIER_COLORS[State.currentWorkbenchTier] or TIER_COLORS[1]
			State.headerTierBadge.Text = string.format("WB Lv.%d", State.currentWorkbenchTier)
			State.headerTierBadge.TextColor3 = tierColor
			State.headerTierBadge.BackgroundColor3 = Color3.fromRGB(36, 42, 52)
		else
			State.headerTierBadge.Text = "Hand"
			State.headerTierBadge.TextColor3 = Color3.fromRGB(185, 190, 200)
			State.headerTierBadge.BackgroundColor3 = Color3.fromRGB(38, 38, 46)
		end
	end
end

local function refreshRecipeCards()
	local inv = InventoryController.GetInventory()
	for _, cardUI in recipeCards do
		local recipe = cardUI.Recipe
		local stationMet = if recipe.RequiredWorkbench > 0
			then State.currentWorkbenchTier >= recipe.RequiredWorkbench
			elseif recipe.Station == "campfire" then State.nearCampfire
			else true
		local bpMet = BlueprintController.HasBlueprint(recipe.Id)
		cardUI.Card.Visible = matchesFilter(recipe, stationMet)

		local localPlayer = Players.LocalPlayer
		local isCreative = localPlayer ~= nil and localPlayer:GetAttribute("IsCreativeMode") == true
		local canAffordAll = true
		for _, row in cardUI.IngredientRows do
			local owned = countItemInInventory(inv, row.Id)
			local itemCfg = Items[row.Id]
			local itemName = if itemCfg then itemCfg.Name else row.Id
			row.Label.Text = string.format("%s: %d / %d", itemName, owned, row.Required)
			if isCreative or owned >= row.Required then
				row.Label.TextColor3 = COLOR_AFFORDABLE
			else
				row.Label.TextColor3 = COLOR_MISSING
				canAffordAll = false
			end
		end

		cardUI.StationLabel.TextColor3 = if stationMet and bpMet then COLOR_TIER_OK else COLOR_TIER_LOCKED
		if not bpMet then
			cardUI.CraftButton.Text = "Need BP"
			cardUI.CraftButton.BackgroundColor3 = COLOR_BTN_DISABLED
			cardUI.CardStroke.Color = COLOR_STROKE_LOCKED
		elseif not stationMet then
			cardUI.CraftButton.Text = if recipe.Station == "campfire"
				then "Campfire"
				else string.format("WB %d", recipe.RequiredWorkbench)
			cardUI.CraftButton.BackgroundColor3 = COLOR_BTN_DISABLED
			cardUI.CardStroke.Color = COLOR_STROKE_LOCKED
		else
			cardUI.CraftButton.Text = "Craft"
			local canClick = canAffordAll and State.activeCraft == nil
			cardUI.CraftButton.BackgroundColor3 = if canClick then COLOR_BTN_READY else COLOR_BTN_DISABLED
			cardUI.CardStroke.Color = if canAffordAll then COLOR_STROKE_READY else COLOR_STROKE_IDLE
		end
	end
end

local function refreshActiveCraftPanel()
	if not State.activeCraftPanel or not State.statusLabel or not State.progressFill then
		return
	end

	if State.activeCraft == nil then
		State.activeCraftPanel.Visible = false
		State.progressFill.Size = UDim2.fromScale(0, 1)
		return
	end

	local recipe = Recipes[State.activeCraft.RecipeId]
	local resultItem = if recipe then Items[recipe.ResultId] else nil
	local resultName = if resultItem then resultItem.Name else State.activeCraft.RecipeId

	local now = Workspace:GetServerTimeNow()
	local duration = math.max(0.01, State.activeCraft.EndTime - State.activeCraft.StartTime)
	local remaining = math.max(0, State.activeCraft.EndTime - now)
	local ratio = math.clamp((now - State.activeCraft.StartTime) / duration, 0, 1)

	State.statusLabel.Text = string.format("Crafting %s (%.1fs)", resultName, remaining)
	State.progressFill.Size = UDim2.fromScale(ratio, 1)
	State.activeCraftPanel.Visible = true
end

local function formatRequirementText(recipe: RecipeConfig): string
	local baseText: string
	if recipe.Station == "campfire" then
		baseText = "[Requires Campfire]"
	elseif recipe.RequiredWorkbench <= 0 then
		baseText = "[Hand Craft - Tier 0]"
	elseif recipe.RequiredWorkbench == 3 then
		baseText = "[Requires Workbench Lv.3]"
	else
		baseText = string.format("[Requires Workbench Lv.%d+]", recipe.RequiredWorkbench)
	end
	if recipe.RequiresBlueprint then
		return baseText .. " [BP]"
	end
	return baseText
end

CraftView.getSortedRecipes = getSortedRecipes
CraftView.refreshFilterButtons = refreshFilterButtons
CraftView.refreshWorkbenchHud = refreshWorkbenchHud
CraftView.refreshRecipeCards = refreshRecipeCards
CraftView.refreshActiveCraftPanel = refreshActiveCraftPanel
CraftView.formatRequirementText = formatRequirementText

return CraftView
