--!strict
-- Построение окна шкафа (TC).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local State = require(script.Parent.TcState)
local TcView = require(script.Parent.TcView)
type ToolCupboardControllerApi = State.ToolCupboardControllerApi

local COLOR_BG = State.COLOR_BG
local COLOR_SLOT = State.COLOR_SLOT
local COLOR_STROKE = State.COLOR_STROKE
local COLOR_OK = State.COLOR_OK
local slotUIs = State.slotUIs
local depositButtons = State.depositButtons
local countInventoryResource = TcView.countInventoryResource
local refreshUi = TcView.refreshUi

local TcGui = {}

-- API ToolCupboardController приходит через Bind (прямой require дал бы цикл).
local ToolCupboardController: ToolCupboardControllerApi = nil :: any

function TcGui.Bind(controller: ToolCupboardControllerApi)
	ToolCupboardController = controller
end

local function createGui()
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("ToolCupboardGui")
	if existing then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "ToolCupboardGui"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 22

	local frame = Instance.new("Frame")
	frame.Name = "ToolCupboardPanel"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.48)
	frame.Size = UDim2.fromOffset(540, 650)
	frame.BackgroundColor3 = COLOR_BG
	frame.BackgroundTransparency = 0.08
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR_STROKE
	stroke.Thickness = 1.6
	stroke.Parent = frame

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Position = UDim2.fromOffset(16, 10)
	title.Size = UDim2.new(1, -64, 0, 24)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextSize = 17
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(240, 242, 248)
	title.Text = "TOOL CUPBOARD (UPKEEP)"
	title.Parent = frame

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.new(1, -12, 0, 10)
	closeBtn.Size = UDim2.fromOffset(28, 26)
	closeBtn.BackgroundColor3 = Color3.fromRGB(165, 55, 55)
	closeBtn.BorderSizePixel = 0
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextSize = 14
	closeBtn.TextColor3 = Color3.new(1, 1, 1)
	closeBtn.Text = "X"
	closeBtn.Parent = frame
	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 6)
	closeCorner.Parent = closeBtn
	closeBtn.Activated:Connect(function()
		ToolCupboardController.Close()
	end)

	local badgesRow = Instance.new("Frame")
	badgesRow.Name = "BadgesRow"
	badgesRow.Position = UDim2.fromOffset(16, 42)
	badgesRow.Size = UDim2.new(1, -32, 0, 26)
	badgesRow.BackgroundTransparency = 1
	badgesRow.Parent = frame

	local function makeBadge(name: string, posX: number, wScale: number): TextLabel
		local lbl = Instance.new("TextLabel")
		lbl.Name = name
		lbl.Position = UDim2.fromScale(posX, 0)
		lbl.Size = UDim2.new(wScale, -4, 1, 0)
		lbl.BackgroundColor3 = Color3.fromRGB(30, 34, 42)
		lbl.BorderSizePixel = 0
		lbl.Font = Enum.Font.GothamBold
		lbl.TextSize = 12
		lbl.TextColor3 = Color3.new(1, 1, 1)
		lbl.Text = ""
		lbl.Parent = badgesRow
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 6)
		c.Parent = lbl
		return lbl
	end

	State.tierBadgeLabel = makeBadge("TierBadge", 0, 0.30)
	State.statusBadgeLabel = makeBadge("StatusBadge", 0.31, 0.36)
	State.pathBadgeLabel = makeBadge("PathBadge", 0.68, 0.32)

	local upkeepLbl = Instance.new("TextLabel")
	upkeepLbl.Name = "UpkeepSummary"
	upkeepLbl.Position = UDim2.fromOffset(16, 74)
	upkeepLbl.Size = UDim2.new(1, -32, 0, 22)
	upkeepLbl.BackgroundTransparency = 1
	upkeepLbl.Font = Enum.Font.GothamMedium
	upkeepLbl.TextSize = 12
	upkeepLbl.TextXAlignment = Enum.TextXAlignment.Left
	upkeepLbl.TextTruncate = Enum.TextTruncate.AtEnd
	upkeepLbl.TextColor3 = Color3.fromRGB(205, 212, 224)
	upkeepLbl.Text = "Upkeep: -"
	upkeepLbl.Parent = frame
	State.upkeepLabel = upkeepLbl

	local defLbl = Instance.new("TextLabel")
	defLbl.Name = "DefenseCapacitySummary"
	defLbl.Position = UDim2.fromOffset(16, 96)
	defLbl.Size = UDim2.new(1, -32, 0, 20)
	defLbl.BackgroundTransparency = 1
	defLbl.Font = Enum.Font.GothamBold
	defLbl.TextSize = 12
	defLbl.TextXAlignment = Enum.TextXAlignment.Left
	defLbl.TextColor3 = COLOR_OK
	defLbl.Text = "Защита базы: 0 / 60 очков"
	defLbl.Parent = frame
	State.defenseCapLabel = defLbl

	local tabsRow = Instance.new("Frame")
	tabsRow.Name = "TabsRow"
	tabsRow.Position = UDim2.fromOffset(16, 120)
	tabsRow.Size = UDim2.new(1, -32, 0, 28)
	tabsRow.BackgroundTransparency = 1
	tabsRow.Parent = frame

	local function makeTabBtn(name: string, posX: number, labelText: string): TextButton
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Position = UDim2.fromScale(posX, 0)
		btn.Size = UDim2.fromScale(0.49, 1)
		btn.BackgroundColor3 = Color3.fromRGB(34, 38, 46)
		btn.BorderSizePixel = 0
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 12
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Text = labelText
		btn.Parent = tabsRow
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 6)
		c.Parent = btn
		return btn
	end

	local upkeepTabBtn = makeTabBtn("UpkeepTabButton", 0, "Содержание и Защита")
	upkeepTabBtn.Activated:Connect(function()
		State.activeTab = "Upkeep"
		refreshUi()
	end)
	State.tabUpkeepBtn = upkeepTabBtn

	local bpTabBtn = makeTabBtn("BlueprintsTabButton", 0.51, "Планировки")
	bpTabBtn.Activated:Connect(function()
		State.activeTab = "Blueprints"
		refreshUi()
	end)
	State.tabBlueprintsBtn = bpTabBtn

	local upkeepContainer = Instance.new("Frame")
	upkeepContainer.Name = "UpkeepTabContainer"
	upkeepContainer.Position = UDim2.fromOffset(0, 152)
	upkeepContainer.Size = UDim2.new(1, 0, 1, -152)
	upkeepContainer.BackgroundTransparency = 1
	upkeepContainer.Parent = frame
	State.upkeepTabFrame = upkeepContainer

	local gridFrame = Instance.new("Frame")
	gridFrame.Name = "SlotsGrid"
	gridFrame.Position = UDim2.fromOffset(16, 2)
	gridFrame.Size = UDim2.fromOffset(508, 224)
	gridFrame.BackgroundTransparency = 1
	gridFrame.Parent = upkeepContainer

	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(121, 68)
	grid.CellPadding = UDim2.fromOffset(8, 8)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = gridFrame

	table.clear(slotUIs)
	for i = 1, Config.Upkeep.TcStorageSlots do
		local btn = Instance.new("TextButton")
		btn.Name = string.format("TcSlot_%d", i)
		btn.LayoutOrder = i
		btn.BackgroundColor3 = COLOR_SLOT
		btn.BorderSizePixel = 0
		btn.Text = ""
		btn.Parent = gridFrame
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 7)
		c.Parent = btn
		local s = Instance.new("UIStroke")
		s.Color = Color3.fromRGB(64, 70, 84)
		s.Thickness = 1
		s.Parent = btn

		local nLbl = Instance.new("TextLabel")
		nLbl.Name = "ItemName"
		nLbl.Position = UDim2.fromOffset(6, 8)
		nLbl.Size = UDim2.new(1, -12, 0, 30)
		nLbl.BackgroundTransparency = 1
		nLbl.Font = Enum.Font.GothamBold
		nLbl.TextSize = 11
		nLbl.TextWrapped = true
		nLbl.TextColor3 = Color3.fromRGB(236, 240, 245)
		nLbl.Text = ""
		nLbl.Parent = btn

		local cLbl = Instance.new("TextLabel")
		cLbl.Name = "ItemCount"
		cLbl.AnchorPoint = Vector2.new(1, 1)
		cLbl.Position = UDim2.new(1, -6, 1, -4)
		cLbl.Size = UDim2.new(1, -12, 0, 18)
		cLbl.BackgroundTransparency = 1
		cLbl.Font = Enum.Font.GothamBold
		cLbl.TextSize = 12
		cLbl.TextXAlignment = Enum.TextXAlignment.Right
		cLbl.TextColor3 = Color3.fromRGB(160, 230, 165)
		cLbl.Text = ""
		cLbl.Parent = btn

		btn.Activated:Connect(function()
			if State.currentState ~= nil and State.currentState.Slots[i] ~= nil then
				Net.GetEvent(Net.Events.ToolCupboardAction):FireServer("Withdraw", i)
			end
		end)

		table.insert(slotUIs, {
			Index = i,
			Button = btn,
			NameLabel = nLbl,
			CountLabel = cLbl,
		})
	end

	local depositTitle = Instance.new("TextLabel")
	depositTitle.Name = "DepositHeader"
	depositTitle.Position = UDim2.fromOffset(16, 232)
	depositTitle.Size = UDim2.new(1, -32, 0, 18)
	depositTitle.BackgroundTransparency = 1
	depositTitle.Font = Enum.Font.GothamMedium
	depositTitle.TextSize = 12
	depositTitle.TextXAlignment = Enum.TextXAlignment.Left
	depositTitle.TextColor3 = Color3.fromRGB(185, 195, 210)
	depositTitle.Text = "Quick Deposit from Inventory (click slot above to withdraw):"
	depositTitle.Parent = upkeepContainer

	local depRow = Instance.new("Frame")
	depRow.Name = "DepositRow"
	depRow.Position = UDim2.fromOffset(16, 254)
	depRow.Size = UDim2.new(1, -32, 0, 62)
	depRow.BackgroundTransparency = 1
	depRow.Parent = upkeepContainer

	local depGrid = Instance.new("UIGridLayout")
	depGrid.CellSize = UDim2.fromOffset(121, 56)
	depGrid.CellPadding = UDim2.fromOffset(8, 0)
	depGrid.SortOrder = Enum.SortOrder.LayoutOrder
	depGrid.Parent = depRow

	table.clear(depositButtons)
	for idx, resId in Config.Upkeep.AllowedResourceIds do
		local dBtn = Instance.new("TextButton")
		dBtn.Name = string.format("Deposit_%s", resId)
		dBtn.LayoutOrder = idx
		dBtn.BackgroundColor3 = Color3.fromRGB(48, 88, 60)
		dBtn.BorderSizePixel = 0
		dBtn.Font = Enum.Font.GothamBold
		dBtn.TextSize = 11
		dBtn.TextWrapped = true
		dBtn.TextColor3 = Color3.new(1, 1, 1)
		dBtn.Text = resId
		dBtn.Parent = depRow
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 7)
		c.Parent = dBtn

		dBtn.Activated:Connect(function()
			local total, slotIdx = countInventoryResource(resId)
			if total > 0 and slotIdx ~= nil then
				Net.GetEvent(Net.Events.ToolCupboardAction):FireServer("Deposit", slotIdx)
			end
		end)

		table.insert(depositButtons, {
			ResourceId = resId,
			Button = dBtn,
		})
	end

	local logHeader = Instance.new("TextLabel")
	logHeader.Name = "DefenseLogHeader"
	logHeader.Position = UDim2.fromOffset(16, 322)
	logHeader.Size = UDim2.new(1, -210, 0, 20)
	logHeader.BackgroundTransparency = 1
	logHeader.Font = Enum.Font.GothamBold
	logHeader.TextSize = 12
	logHeader.TextXAlignment = Enum.TextXAlignment.Left
	logHeader.TextColor3 = Color3.fromRGB(220, 228, 240)
	logHeader.Text = "Журнал обороны (последние 5):"
	logHeader.Parent = upkeepContainer

	local selfRaidBtn = Instance.new("TextButton")
	selfRaidBtn.Name = "SelfRaidTestButton"
	selfRaidBtn.AnchorPoint = Vector2.new(1, 0)
	selfRaidBtn.Position = UDim2.new(1, -16, 0, 318)
	selfRaidBtn.Size = UDim2.fromOffset(186, 28)
	selfRaidBtn.BackgroundColor3 = Color3.fromRGB(168, 72, 42)
	selfRaidBtn.BorderSizePixel = 0
	selfRaidBtn.Font = Enum.Font.GothamBold
	selfRaidBtn.TextSize = 11
	selfRaidBtn.TextColor3 = Color3.new(1, 1, 1)
	selfRaidBtn.Text = "Тест защиты (Self-Raid)"
	selfRaidBtn.Parent = upkeepContainer
	local srCorner = Instance.new("UICorner")
	srCorner.CornerRadius = UDim.new(0, 6)
	srCorner.Parent = selfRaidBtn
	selfRaidBtn.Activated:Connect(function()
		ToolCupboardController.Close()
		Net.GetEvent(Net.Events.ToolCupboardAction):FireServer("StartSelfRaid")
	end)

	local logScroll = Instance.new("ScrollingFrame")
	logScroll.Name = "DefenseLogList"
	logScroll.Position = UDim2.fromOffset(16, 350)
	logScroll.Size = UDim2.fromOffset(508, 134)
	logScroll.BackgroundColor3 = Color3.fromRGB(15, 17, 22)
	logScroll.BackgroundTransparency = 0.2
	logScroll.BorderSizePixel = 0
	logScroll.ScrollBarThickness = 5
	logScroll.CanvasSize = UDim2.fromOffset(0, 0)
	logScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	logScroll.Parent = upkeepContainer

	local logCorner = Instance.new("UICorner")
	logCorner.CornerRadius = UDim.new(0, 6)
	logCorner.Parent = logScroll

	local logPad = Instance.new("UIPadding")
	logPad.PaddingTop = UDim.new(0, 4)
	logPad.PaddingBottom = UDim.new(0, 4)
	logPad.PaddingLeft = UDim.new(0, 4)
	logPad.PaddingRight = UDim.new(0, 4)
	logPad.Parent = logScroll

	local logLayout = Instance.new("UIListLayout")
	logLayout.Padding = UDim.new(0, 4)
	logLayout.SortOrder = Enum.SortOrder.LayoutOrder
	logLayout.Parent = logScroll

	State.defenseLogListFrame = logScroll

	local bpContainer = Instance.new("Frame")
	bpContainer.Name = "BlueprintsTabContainer"
	bpContainer.Position = UDim2.fromOffset(0, 152)
	bpContainer.Size = UDim2.new(1, 0, 1, -152)
	bpContainer.BackgroundTransparency = 1
	bpContainer.Visible = false
	bpContainer.Parent = frame
	State.blueprintsTabFrame = bpContainer

	local bpHeader = Instance.new("TextLabel")
	bpHeader.Name = "BlueprintsHeader"
	bpHeader.Position = UDim2.fromOffset(16, 4)
	bpHeader.Size = UDim2.new(1, -32, 0, 20)
	bpHeader.BackgroundTransparency = 1
	bpHeader.Font = Enum.Font.GothamBold
	bpHeader.TextSize = 13
	bpHeader.TextXAlignment = Enum.TextXAlignment.Left
	bpHeader.TextColor3 = Color3.fromRGB(225, 232, 245)
	bpHeader.Text = "Чертежи планировки базы (относительно TC, без лута):"
	bpHeader.Parent = bpContainer

	local bpHint = Instance.new("TextLabel")
	bpHint.Name = "BlueprintsHint"
	bpHint.Position = UDim2.fromOffset(16, 24)
	bpHint.Size = UDim2.new(1, -32, 0, 18)
	bpHint.BackgroundTransparency = 1
	bpHint.Font = Enum.Font.Gotham
	bpHint.TextSize = 11
	bpHint.TextXAlignment = Enum.TextXAlignment.Left
	bpHint.TextColor3 = Color3.fromRGB(165, 180, 205)
	bpHint.Text =
		"Загрузка проверяет ресурсы в TC и возвращает 80% ресурсов старых модулей"
	bpHint.Parent = bpContainer

	local bpScroll = Instance.new("ScrollingFrame")
	bpScroll.Name = "BlueprintsList"
	bpScroll.Position = UDim2.fromOffset(16, 48)
	bpScroll.Size = UDim2.fromOffset(508, 434)
	bpScroll.BackgroundColor3 = Color3.fromRGB(15, 17, 22)
	bpScroll.BackgroundTransparency = 0.25
	bpScroll.BorderSizePixel = 0
	bpScroll.ScrollBarThickness = 5
	bpScroll.CanvasSize = UDim2.fromOffset(0, 0)
	bpScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	bpScroll.Parent = bpContainer

	local bpPad = Instance.new("UIPadding")
	bpPad.PaddingTop = UDim.new(0, 6)
	bpPad.PaddingBottom = UDim.new(0, 6)
	bpPad.PaddingLeft = UDim.new(0, 6)
	bpPad.PaddingRight = UDim.new(0, 6)
	bpPad.Parent = bpScroll

	local bpLayout = Instance.new("UIListLayout")
	bpLayout.Padding = UDim.new(0, 8)
	bpLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bpLayout.Parent = bpScroll

	State.blueprintsListFrame = bpScroll

	gui.Parent = playerGui
	State.mainFrame = frame
end

TcGui.createGui = createGui

return TcGui
