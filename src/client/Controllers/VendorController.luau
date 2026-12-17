--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Vendors = require(ReplicatedStorage.Shared.configs.Vendors)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Signal)
local InventoryController = require(script.Parent.InventoryController)
local InventoryUIController = require(script.Parent.InventoryUIController)
local LootController = require(script.Parent.LootController)
local CraftingController = require(script.Parent.CraftingController)
local Types = require(ReplicatedStorage.Shared.Types)
local State = require(script.Parent.Vendor.VendorState)
local VendorCards = require(script.Parent.Vendor.VendorCards)
local VendorGui = require(script.Parent.Vendor.VendorGui)

type Inventory = Types.Inventory
type VendorId = Types.VendorId

local COLOR_FEEDBACK_OK = State.COLOR_FEEDBACK_OK
local updateStarterKitCard = VendorCards.updateStarterKitCard
local refreshOffers = VendorCards.refreshOffers
local buildOfferCards = VendorCards.buildOfferCards
local createVendorGui = VendorGui.createVendorGui

local COLOR_FEEDBACK_ERR = Color3.fromRGB(145, 50, 50)

local activeNpcPosition: Vector3? = nil

local feedbackHideAt = 0

local isOpen = false

local isInitialized = false

local openChangedSignal: Signal.Signal<boolean> = Signal.new()

local VendorController = {
	OpenChanged = openChangedSignal,
}

function VendorController.IsOpen(): boolean
	return isOpen
end

function VendorController.GetActiveVendorId(): VendorId?
	return State.activeVendorId
end

function VendorController.SetOpen(open: boolean)
	local changed = isOpen ~= open
	isOpen = open
	if not open then
		State.activeVendorId = nil
		activeNpcPosition = nil
		if State.feedbackBanner then
			State.feedbackBanner.Visible = false
		end
	end
	if State.mainFrame then
		State.mainFrame.Visible = open
	end
	if changed then
		openChangedSignal:Fire(open)
	end
end

function VendorController.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	createVendorGui()

	Net.GetEvent(Net.Events.VendorOpen).OnClientEvent:Connect(function(vendorIdAny: any, npcPosAny: any)
		local vendorCfg = Vendors.Get(vendorIdAny)
		if not vendorCfg then
			return
		end

		if InventoryUIController.IsOpen() then
			InventoryUIController.SetOpen(false)
		end
		if CraftingController.IsOpen() then
			CraftingController.SetOpen(false)
		end

		State.activeVendorId = vendorCfg.Id
		activeNpcPosition = if typeof(npcPosAny) == "Vector3" then npcPosAny else nil

		if State.accentBar then
			State.accentBar.BackgroundColor3 = vendorCfg.AccentColor
		end
		if State.titleLabel then
			State.titleLabel.Text = vendorCfg.Name
		end
		if State.roleLabel then
			State.roleLabel.Text = vendorCfg.RoleTitle
		end
		if State.feedbackBanner then
			State.feedbackBanner.Visible = false
		end

		buildOfferCards(vendorCfg)
		refreshOffers()
		VendorController.SetOpen(true)
	end)

	Net.GetEvent(Net.Events.VendorTradeFeedback).OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" or type(payload.Message) ~= "string" then
			return
		end
		if State.feedbackBanner and State.feedbackLabel then
			State.feedbackBanner.BackgroundColor3 = if payload.Success == true
				then COLOR_FEEDBACK_OK
				else COLOR_FEEDBACK_ERR
			State.feedbackLabel.Text = payload.Message
			State.feedbackBanner.Visible = true
			feedbackHideAt = os.clock() + 3.0
		end
		refreshOffers()
	end)

	InventoryController.OnChanged(function(_inv: Inventory)
		if isOpen then
			refreshOffers()
		end
	end)

	InventoryUIController.OpenChanged:Connect(function(open: boolean)
		if open and isOpen then
			VendorController.SetOpen(false)
		end
	end)

	LootController.OpenChanged:Connect(function(open: boolean)
		if open and isOpen then
			VendorController.SetOpen(false)
		end
	end)

	CraftingController.OpenChanged:Connect(function(open: boolean)
		if open and isOpen then
			VendorController.SetOpen(false)
		end
	end)

	local localPlayer = Players.LocalPlayer
	if localPlayer then
		localPlayer:GetAttributeChangedSignal("InRaid"):Connect(function()
			if localPlayer:GetAttribute("InRaid") == true and isOpen then
				VendorController.SetOpen(false)
			end
		end)
		localPlayer:GetAttributeChangedSignal("StarterKitReadyAt"):Connect(function()
			if isOpen then
				updateStarterKitCard()
			end
		end)
	end

	UserInputService.InputBegan:Connect(function(input: InputObject, _gameProcessedEvent: boolean)
		if isOpen and input.KeyCode == Enum.KeyCode.Escape then
			VendorController.SetOpen(false)
		end
	end)

	local lastKitTick = 0
	RunService.RenderStepped:Connect(function()
		if isOpen and State.activeVendorId == "quartermaster" and (os.clock() - lastKitTick) >= 1.0 then
			lastKitTick = os.clock()
			updateStarterKitCard()
		end
		if State.feedbackBanner and State.feedbackBanner.Visible and os.clock() >= feedbackHideAt then
			State.feedbackBanner.Visible = false
		end
		if isOpen and activeNpcPosition ~= nil and localPlayer and localPlayer.Character then
			local hrp = localPlayer.Character:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				if (hrp.Position - activeNpcPosition).Magnitude > (Config.VendorHub.InteractDistance + 3) then
					VendorController.SetOpen(false)
				end
			end
		end
	end)
end

VendorGui.Bind(VendorController)

return VendorController
