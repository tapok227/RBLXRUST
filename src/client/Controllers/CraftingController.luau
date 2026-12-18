--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Signal)
local InventoryController = require(script.Parent.InventoryController)
local InventoryUIController = require(script.Parent.InventoryUIController)
local LootController = require(script.Parent.LootController)
local BlueprintController = require(script.Parent.BlueprintController)
local Types = require(ReplicatedStorage.Shared.Types)
local State = require(script.Parent.Crafting.CraftState)
local CraftView = require(script.Parent.Crafting.CraftView)
local CraftGui = require(script.Parent.Crafting.CraftGui)

type Inventory = Types.Inventory
type CraftingState = Types.CraftingState

local refreshWorkbenchHud = CraftView.refreshWorkbenchHud
local refreshRecipeCards = CraftView.refreshRecipeCards
local refreshActiveCraftPanel = CraftView.refreshActiveCraftPanel
local createCraftingGui = CraftGui.createCraftingGui

local isOpen = false

local isInitialized = false

local openChangedSignal: Signal.Signal<boolean> = Signal.new()

local CraftingController = {
	OpenChanged = openChangedSignal,
}

function CraftingController.IsOpen(): boolean
	return isOpen
end

function CraftingController.SetOpen(open: boolean)
	local changed = isOpen ~= open
	isOpen = open
	if State.mainFrame then
		State.mainFrame.Visible = open
	end
	if changed then
		openChangedSignal:Fire(open)
	end
end

function CraftingController.Toggle()
	CraftingController.SetOpen(not isOpen)
end

function CraftingController.GetActiveCraft(): CraftingState?
	return State.activeCraft
end

function CraftingController.GetWorkbenchTier(): number
	return State.currentWorkbenchTier
end

local function updateWorkbenchTierFromPlayer(localPlayer: Player)
	local attr = localPlayer:GetAttribute("WorkbenchTier")
	local nextTier = if typeof(attr) == "number" then math.clamp(math.floor(attr), 0, 3) else 0
	if nextTier ~= State.currentWorkbenchTier then
		State.currentWorkbenchTier = nextTier
		refreshWorkbenchHud()
		refreshRecipeCards()
	end
end

local function updateCampfireFromPlayer(localPlayer: Player)
	local nextNear = localPlayer:GetAttribute("NearCampfire") == true
	if nextNear ~= State.nearCampfire then
		State.nearCampfire = nextNear
		refreshRecipeCards()
	end
end

function CraftingController.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	createCraftingGui()

	local localPlayer = Players.LocalPlayer
	if localPlayer then
		updateWorkbenchTierFromPlayer(localPlayer)
		updateCampfireFromPlayer(localPlayer)
		refreshWorkbenchHud()
		refreshRecipeCards()

		localPlayer:GetAttributeChangedSignal("WorkbenchTier"):Connect(function()
			updateWorkbenchTierFromPlayer(localPlayer)
		end)

		localPlayer:GetAttributeChangedSignal("NearCampfire"):Connect(function()
			updateCampfireFromPlayer(localPlayer)
		end)

		localPlayer:GetAttributeChangedSignal("IsCreativeMode"):Connect(function()
			refreshRecipeCards()
		end)
	end

	InventoryController.OnChanged(function(_inv: Inventory)
		refreshRecipeCards()
	end)

	BlueprintController.Changed:Connect(function()
		refreshRecipeCards()
	end)

	InventoryUIController.OpenChanged:Connect(function(open: boolean)
		if open and (LootController.IsOpen() or InventoryUIController.HasActiveInterceptor()) then
			CraftingController.SetOpen(false)
			return
		end
		CraftingController.SetOpen(open)
	end)

	LootController.OpenChanged:Connect(function(open: boolean)
		if open then
			CraftingController.SetOpen(false)
		end
	end)

	local stateSyncEvent = Net.GetEvent(Net.Events.CraftStateSync)
	stateSyncEvent.OnClientEvent:Connect(function(state: any)
		if
			type(state) == "table"
			and type(state.RecipeId) == "string"
			and type(state.StartTime) == "number"
			and type(state.EndTime) == "number"
		then
			State.activeCraft = {
				RecipeId = state.RecipeId,
				StartTime = state.StartTime,
				EndTime = state.EndTime,
			}
		else
			State.activeCraft = nil
		end
		refreshRecipeCards()
		refreshActiveCraftPanel()
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil or gameProcessedEvent then
			return
		end

		-- Q (как в Rust): C — присед (Combat/WeaponState).
		if input.KeyCode == Enum.KeyCode.Q then
			CraftingController.Toggle()
		end
	end)

	RunService.RenderStepped:Connect(function()
		if State.activeCraft ~= nil then
			refreshActiveCraftPanel()
		end
	end)
end

CraftGui.Bind(CraftingController)

return CraftingController
