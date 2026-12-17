--!strict
-- Построение UI рейда: выбор цели, HUD, тост отчёта, тревога, оверлей подготовки.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local State = require(script.Parent.RaidState)
local RaidTargets = require(script.Parent.RaidTargets)
type RaidControllerApi = State.RaidControllerApi

local tierFilterButtons = State.tierFilterButtons
local refreshTargetListUi = RaidTargets.refreshTargetListUi

local RaidGui = {}

-- API RaidController приходит через Bind (прямой require дал бы цикл).
local RaidController: RaidControllerApi = nil :: any

function RaidGui.Bind(controller: RaidControllerApi)
	RaidController = controller
end

local function createRaidGui()
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("RaidGui")
	if existing then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "RaidGui"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	-- 1. Top Raid HUD bar
	local topBar = Instance.new("Frame")
	topBar.Name = "RaidHudFrame"
	topBar.AnchorPoint = Vector2.new(0.5, 0)
	topBar.Position = UDim2.new(0.5, 0, 0, 12)
	topBar.Size = UDim2.fromOffset(650, 62)
	topBar.BackgroundColor3 = Color3.fromRGB(98, 24, 28)
	topBar.BackgroundTransparency = 0.08
	topBar.BorderSizePixel = 0
	topBar.Visible = false
	topBar.Parent = screenGui

	local topCorner = Instance.new("UICorner")
	topCorner.CornerRadius = UDim.new(0, 8)
	topCorner.Parent = topBar

	local topStroke = Instance.new("UIStroke")
	topStroke.Color = Color3.fromRGB(245, 95, 95)
	topStroke.Thickness = 1.5
	topStroke.Parent = topBar

	local statusLbl = Instance.new("TextLabel")
	statusLbl.Name = "StatusLabel"
	statusLbl.Position = UDim2.fromOffset(14, 6)
	statusLbl.Size = UDim2.new(1, -246, 0, 22)
	statusLbl.BackgroundTransparency = 1
	statusLbl.Font = Enum.Font.GothamBold
	statusLbl.TextSize = 14
	statusLbl.TextColor3 = Color3.new(1, 1, 1)
	statusLbl.TextXAlignment = Enum.TextXAlignment.Left
	statusLbl.TextTruncate = Enum.TextTruncate.AtEnd
	statusLbl.Text = ""
	statusLbl.Parent = topBar

	local metaLbl = Instance.new("TextLabel")
	metaLbl.Name = "MetaLabel"
	metaLbl.Position = UDim2.fromOffset(14, 30)
	metaLbl.Size = UDim2.new(1, -246, 0, 22)
	metaLbl.BackgroundTransparency = 1
	metaLbl.Font = Enum.Font.GothamMedium
	metaLbl.TextSize = 12
	metaLbl.TextColor3 = Color3.fromRGB(255, 225, 195)
	metaLbl.TextXAlignment = Enum.TextXAlignment.Left
	metaLbl.TextTruncate = Enum.TextTruncate.AtEnd
	metaLbl.Text = ""
	metaLbl.Parent = topBar

	local extractBtn = Instance.new("TextButton")
	extractBtn.Name = "ExtractButton"
	extractBtn.AnchorPoint = Vector2.new(1, 0.5)
	extractBtn.Position = UDim2.new(1, -100, 0.5, 0)
	extractBtn.Size = UDim2.fromOffset(124, 36)
	extractBtn.BackgroundColor3 = Color3.fromRGB(70, 74, 82)
	extractBtn.BorderSizePixel = 0
	extractBtn.Font = Enum.Font.GothamBold
	extractBtn.TextSize = 12
	extractBtn.TextColor3 = Color3.new(1, 1, 1)
	extractBtn.Text = "TC Required"
	extractBtn.Parent = topBar

	local extractCorner = Instance.new("UICorner")
	extractCorner.CornerRadius = UDim.new(0, 6)
	extractCorner.Parent = extractBtn

	extractBtn.MouseButton1Click:Connect(function()
		Net.GetEvent(Net.Events.RaidExtractRequest):FireServer()
	end)

	local abandonBtn = Instance.new("TextButton")
	abandonBtn.Name = "AbandonButton"
	abandonBtn.AnchorPoint = Vector2.new(1, 0.5)
	abandonBtn.Position = UDim2.new(1, -10, 0.5, 0)
	abandonBtn.Size = UDim2.fromOffset(82, 36)
	abandonBtn.BackgroundColor3 = Color3.fromRGB(130, 44, 44)
	abandonBtn.BorderSizePixel = 0
	abandonBtn.Font = Enum.Font.GothamBold
	abandonBtn.TextSize = 12
	abandonBtn.TextColor3 = Color3.new(1, 1, 1)
	abandonBtn.Text = "Abandon"
	abandonBtn.Parent = topBar

	local abandonCorner = Instance.new("UICorner")
	abandonCorner.CornerRadius = UDim.new(0, 6)
	abandonCorner.Parent = abandonBtn

	abandonBtn.MouseButton1Click:Connect(function()
		Net.GetEvent(Net.Events.RaidAbandonRequest):FireServer()
	end)

	-- 2. Defense Report notification toast
	local reportToast = Instance.new("TextLabel")
	reportToast.Name = "DefenseReportToast"
	reportToast.AnchorPoint = Vector2.new(0.5, 0)
	reportToast.Position = UDim2.new(0.5, 0, 0, 82)
	reportToast.Size = UDim2.fromOffset(580, 44)
	reportToast.BackgroundColor3 = Color3.fromRGB(28, 72, 110)
	reportToast.BackgroundTransparency = 0.08
	reportToast.BorderSizePixel = 0
	reportToast.Font = Enum.Font.GothamBold
	reportToast.TextSize = 13
	reportToast.TextColor3 = Color3.new(1, 1, 1)
	reportToast.TextWrapped = true
	reportToast.Text = ""
	reportToast.Visible = false
	reportToast.Parent = screenGui
	local reportCorner = Instance.new("UICorner")
	reportCorner.CornerRadius = UDim.new(0, 8)
	reportCorner.Parent = reportToast

	-- 3. Raid Target Selection Modal
	local modal = Instance.new("Frame")
	modal.Name = "RaidSelectFrame"
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.5)
	modal.Size = UDim2.fromOffset(600, 476)
	modal.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
	modal.BackgroundTransparency = 0.05
	modal.BorderSizePixel = 0
	modal.Visible = false
	modal.Parent = screenGui

	local modalCorner = Instance.new("UICorner")
	modalCorner.CornerRadius = UDim.new(0, 10)
	modalCorner.Parent = modal

	local modalStroke = Instance.new("UIStroke")
	modalStroke.Color = Color3.fromRGB(190, 60, 60)
	modalStroke.Thickness = 2
	modalStroke.Parent = modal

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Name = "TitleLabel"
	titleLbl.Position = UDim2.fromOffset(16, 12)
	titleLbl.Size = UDim2.new(1, -390, 0, 26)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBold
	titleLbl.TextSize = 16
	titleLbl.TextColor3 = Color3.fromRGB(255, 220, 220)
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.Text = "RAID INTEL"
	titleLbl.Parent = modal

	local tierBadge = Instance.new("TextLabel")
	tierBadge.Name = "YourTierBadge"
	tierBadge.AnchorPoint = Vector2.new(1, 0)
	tierBadge.Position = UDim2.new(1, -264, 0, 10)
	tierBadge.Size = UDim2.fromOffset(112, 28)
	tierBadge.BackgroundColor3 = Color3.fromRGB(45, 92, 68)
	tierBadge.BorderSizePixel = 0
	tierBadge.Font = Enum.Font.GothamBold
	tierBadge.TextSize = 12
	tierBadge.TextColor3 = Color3.new(1, 1, 1)
	tierBadge.Text = "Your Base: Tier 0"
	tierBadge.Parent = modal
	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(0, 6)
	badgeCorner.Parent = tierBadge

	local freeBtn = Instance.new("TextButton")
	freeBtn.Name = "FreeRefreshButton"
	freeBtn.AnchorPoint = Vector2.new(1, 0)
	freeBtn.Position = UDim2.new(1, -162, 0, 10)
	freeBtn.Size = UDim2.fromOffset(96, 28)
	freeBtn.BackgroundColor3 = Color3.fromRGB(52, 54, 66)
	freeBtn.BorderSizePixel = 0
	freeBtn.Font = Enum.Font.GothamBold
	freeBtn.TextSize = 11
	freeBtn.TextColor3 = Color3.fromRGB(235, 235, 240)
	freeBtn.Text = "Free 10:00"
	freeBtn.Parent = modal
	local freeCorner = Instance.new("UICorner")
	freeCorner.CornerRadius = UDim.new(0, 6)
	freeCorner.Parent = freeBtn
	freeBtn.MouseButton1Click:Connect(function()
		Net.GetEvent(Net.Events.RaidRefreshRequest):FireServer(State.selectedTierFilter, false)
	end)

	local paidBtn = Instance.new("TextButton")
	paidBtn.Name = "PaidRefreshButton"
	paidBtn.AnchorPoint = Vector2.new(1, 0)
	paidBtn.Position = UDim2.new(1, -48, 0, 10)
	paidBtn.Size = UDim2.fromOffset(108, 28)
	paidBtn.BackgroundColor3 = Color3.fromRGB(165, 115, 42)
	paidBtn.BorderSizePixel = 0
	paidBtn.Font = Enum.Font.GothamBold
	paidBtn.TextSize = 11
	paidBtn.TextColor3 = Color3.new(1, 1, 1)
	paidBtn.Text = string.format("Reroll (%d Scrap)", Config.Raid.IntelPaidRefreshScrap)
	paidBtn.Parent = modal
	local paidCorner = Instance.new("UICorner")
	paidCorner.CornerRadius = UDim.new(0, 6)
	paidCorner.Parent = paidBtn
	paidBtn.MouseButton1Click:Connect(function()
		Net.GetEvent(Net.Events.RaidRefreshRequest):FireServer(State.selectedTierFilter, true)
	end)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.new(1, -12, 0, 10)
	closeBtn.Size = UDim2.fromOffset(28, 28)
	closeBtn.BackgroundColor3 = Color3.fromRGB(150, 48, 48)
	closeBtn.BorderSizePixel = 0
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextSize = 14
	closeBtn.TextColor3 = Color3.new(1, 1, 1)
	closeBtn.Text = "X"
	closeBtn.Parent = modal

	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 6)
	closeCorner.Parent = closeBtn

	closeBtn.MouseButton1Click:Connect(function()
		RaidController.CloseTargetList()
	end)

	local filterRow = Instance.new("Frame")
	filterRow.Name = "TierFilterRow"
	filterRow.Position = UDim2.fromOffset(16, 44)
	filterRow.Size = UDim2.new(1, -32, 0, 28)
	filterRow.BackgroundTransparency = 1
	filterRow.Parent = modal

	local filterLayout = Instance.new("UIListLayout")
	filterLayout.FillDirection = Enum.FillDirection.Horizontal
	filterLayout.Padding = UDim.new(0, 8)
	filterLayout.SortOrder = Enum.SortOrder.LayoutOrder
	filterLayout.Parent = filterRow

	table.clear(tierFilterButtons)
	local filterDefs = {
		{ Tier = 1, Label = "Tier 1" },
		{ Tier = 2, Label = "Tier 2" },
		{ Tier = 3, Label = "Tier 3" },
	}
	for idx, def in filterDefs do
		local fBtn = Instance.new("TextButton")
		fBtn.Name = string.format("FilterTier_%d", def.Tier)
		fBtn.LayoutOrder = idx
		fBtn.Size = UDim2.fromOffset(108, 26)
		fBtn.BackgroundColor3 = if def.Tier == 1 then Color3.fromRGB(175, 55, 55) else Color3.fromRGB(48, 50, 60)
		fBtn.BorderSizePixel = 0
		fBtn.Font = Enum.Font.GothamBold
		fBtn.TextSize = 12
		fBtn.TextColor3 = Color3.new(1, 1, 1)
		fBtn.Text = def.Label
		fBtn.Parent = filterRow
		local fCorner = Instance.new("UICorner")
		fCorner.CornerRadius = UDim.new(0, 6)
		fCorner.Parent = fBtn
		fBtn.MouseButton1Click:Connect(function()
			State.selectedTierFilter = def.Tier
			refreshTargetListUi()
			Net.GetEvent(Net.Events.RaidListRequest):FireServer(State.selectedTierFilter)
		end)
		tierFilterButtons[def.Tier] = fBtn
	end

	local listStatus = Instance.new("TextLabel")
	listStatus.Name = "StatusText"
	listStatus.Position = UDim2.fromOffset(16, 76)
	listStatus.Size = UDim2.new(1, -32, 0, 20)
	listStatus.BackgroundTransparency = 1
	listStatus.Font = Enum.Font.Gotham
	listStatus.TextSize = 12
	listStatus.TextColor3 = Color3.fromRGB(190, 190, 200)
	listStatus.TextXAlignment = Enum.TextXAlignment.Left
	listStatus.Text = "Select a base to raid:"
	listStatus.Parent = modal

	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "TargetList"
	scroller.Position = UDim2.fromOffset(14, 100)
	scroller.Size = UDim2.new(1, -28, 1, -114)
	scroller.BackgroundColor3 = Color3.fromRGB(16, 16, 22)
	scroller.BackgroundTransparency = 0.2
	scroller.BorderSizePixel = 0
	scroller.ScrollBarThickness = 6
	scroller.CanvasSize = UDim2.fromOffset(0, 0)
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.Parent = modal

	local listPadding = Instance.new("UIPadding")
	listPadding.PaddingTop = UDim.new(0, 6)
	listPadding.PaddingBottom = UDim.new(0, 6)
	listPadding.PaddingLeft = UDim.new(0, 6)
	listPadding.PaddingRight = UDim.new(0, 6)
	listPadding.Parent = scroller

	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 8)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = scroller

	State.hudFrame = topBar
	State.hudStatusLabel = statusLbl
	State.hudMetaLabel = metaLbl
	State.extractButton = extractBtn
	State.abandonButton = abandonBtn
	State.reportToastLabel = reportToast
	State.selectFrame = modal
	State.selectStatusLabel = listStatus
	State.playerTierBadgeLabel = tierBadge
	State.freeRefreshButton = freeBtn
	State.paidRefreshButton = paidBtn
	State.targetListContainer = scroller

	-- 4. Active Raid Defense Alarm prompt (15s)
	local aFrame = Instance.new("Frame")
	aFrame.Name = "RaidAlarmFrame"
	aFrame.AnchorPoint = Vector2.new(0.5, 0)
	aFrame.Position = UDim2.new(0.5, 0, 0, 86)
	aFrame.Size = UDim2.fromOffset(470, 148)
	aFrame.BackgroundColor3 = Color3.fromRGB(34, 16, 20)
	aFrame.BackgroundTransparency = 0.05
	aFrame.BorderSizePixel = 0
	aFrame.Visible = false
	aFrame.Parent = screenGui

	local aCorner = Instance.new("UICorner")
	aCorner.CornerRadius = UDim.new(0, 10)
	aCorner.Parent = aFrame

	local aStroke = Instance.new("UIStroke")
	aStroke.Color = Color3.fromRGB(245, 75, 75)
	aStroke.Thickness = 2
	aStroke.Parent = aFrame

	local aTitle = Instance.new("TextLabel")
	aTitle.Name = "AlarmTitle"
	aTitle.Position = UDim2.fromOffset(16, 10)
	aTitle.Size = UDim2.new(1, -32, 0, 24)
	aTitle.BackgroundTransparency = 1
	aTitle.Font = Enum.Font.GothamBold
	aTitle.TextSize = 16
	aTitle.TextColor3 = Color3.fromRGB(255, 110, 110)
	aTitle.TextXAlignment = Enum.TextXAlignment.Left
	aTitle.Text = "ТРЕВОГА: БАЗА ПОД АТАКОЙ!"
	aTitle.Parent = aFrame

	local aBody = Instance.new("TextLabel")
	aBody.Name = "AlarmBody"
	aBody.Position = UDim2.fromOffset(16, 36)
	aBody.Size = UDim2.new(1, -32, 0, 38)
	aBody.BackgroundTransparency = 1
	aBody.Font = Enum.Font.GothamMedium
	aBody.TextSize = 13
	aBody.TextColor3 = Color3.fromRGB(245, 245, 250)
	aBody.TextWrapped = true
	aBody.TextXAlignment = Enum.TextXAlignment.Left
	aBody.Text = "Вашу базу штурмуют! Вернуться к обороне?"
	aBody.Parent = aFrame

	local aTimer = Instance.new("TextLabel")
	aTimer.Name = "AlarmTimer"
	aTimer.Position = UDim2.fromOffset(16, 76)
	aTimer.Size = UDim2.new(1, -32, 0, 20)
	aTimer.BackgroundTransparency = 1
	aTimer.Font = Enum.Font.GothamBold
	aTimer.TextSize = 12
	aTimer.TextColor3 = Color3.fromRGB(255, 210, 105)
	aTimer.TextXAlignment = Enum.TextXAlignment.Left
	aTimer.Text = "Осталось времени: 15с"
	aTimer.Parent = aFrame

	local acceptBtn = Instance.new("TextButton")
	acceptBtn.Name = "AcceptDefenseButton"
	acceptBtn.Position = UDim2.fromOffset(16, 102)
	acceptBtn.Size = UDim2.fromOffset(210, 34)
	acceptBtn.BackgroundColor3 = Color3.fromRGB(40, 155, 82)
	acceptBtn.BorderSizePixel = 0
	acceptBtn.Font = Enum.Font.GothamBold
	acceptBtn.TextSize = 13
	acceptBtn.TextColor3 = Color3.new(1, 1, 1)
	acceptBtn.Text = "Защищать базу"
	acceptBtn.Parent = aFrame
	local accCorner = Instance.new("UICorner")
	accCorner.CornerRadius = UDim.new(0, 6)
	accCorner.Parent = acceptBtn
	acceptBtn.MouseButton1Click:Connect(function()
		if State.activeAlarmRaidId ~= nil then
			local rid = State.activeAlarmRaidId
			State.activeAlarmRaidId = nil
			State.activeAlarmExpiresAt = 0
			aFrame.Visible = false
			Net.GetEvent(Net.Events.RaidAlarmResponse):FireServer(true, rid)
		end
	end)

	local declineBtn = Instance.new("TextButton")
	declineBtn.Name = "DeclineDefenseButton"
	declineBtn.Position = UDim2.fromOffset(244, 102)
	declineBtn.Size = UDim2.fromOffset(210, 34)
	declineBtn.BackgroundColor3 = Color3.fromRGB(78, 82, 92)
	declineBtn.BorderSizePixel = 0
	declineBtn.Font = Enum.Font.GothamBold
	declineBtn.TextSize = 13
	declineBtn.TextColor3 = Color3.new(1, 1, 1)
	declineBtn.Text = "Игнорировать"
	declineBtn.Parent = aFrame
	local decCorner = Instance.new("UICorner")
	decCorner.CornerRadius = UDim.new(0, 6)
	decCorner.Parent = declineBtn
	declineBtn.MouseButton1Click:Connect(function()
		local rid = State.activeAlarmRaidId
		State.activeAlarmRaidId = nil
		State.activeAlarmExpiresAt = 0
		aFrame.Visible = false
		if rid ~= nil then
			Net.GetEvent(Net.Events.RaidAlarmResponse):FireServer(false, rid)
		end
	end)

	-- 5. Active Raid Defense 6s Prep screen
	local pFrame = Instance.new("Frame")
	pFrame.Name = "DefensePrepOverlay"
	pFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	pFrame.Position = UDim2.fromScale(0.5, 0.42)
	pFrame.Size = UDim2.fromOffset(440, 140)
	pFrame.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
	pFrame.BackgroundTransparency = 0.06
	pFrame.BorderSizePixel = 0
	pFrame.Visible = false
	pFrame.Parent = screenGui

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 12)
	pCorner.Parent = pFrame

	local pStroke = Instance.new("UIStroke")
	pStroke.Color = Color3.fromRGB(85, 195, 255)
	pStroke.Thickness = 2
	pStroke.Parent = pFrame

	local pTitle = Instance.new("TextLabel")
	pTitle.Name = "PrepTitle"
	pTitle.Position = UDim2.fromOffset(16, 16)
	pTitle.Size = UDim2.new(1, -32, 0, 28)
	pTitle.BackgroundTransparency = 1
	pTitle.Font = Enum.Font.GothamBold
	pTitle.TextSize = 18
	pTitle.TextColor3 = Color3.fromRGB(120, 220, 255)
	pTitle.Text = "ПОДГОТОВКА К ОБОРОНЕ"
	pTitle.Parent = pFrame

	local pTimer = Instance.new("TextLabel")
	pTimer.Name = "PrepTimer"
	pTimer.Position = UDim2.fromOffset(16, 52)
	pTimer.Size = UDim2.new(1, -32, 0, 32)
	pTimer.BackgroundTransparency = 1
	pTimer.Font = Enum.Font.GothamBold
	pTimer.TextSize = 22
	pTimer.TextColor3 = Color3.new(1, 1, 1)
	pTimer.Text = "Телепортация к TC через 6с..."
	pTimer.Parent = pFrame

	local pSub = Instance.new("TextLabel")
	pSub.Name = "PrepSub"
	pSub.Position = UDim2.fromOffset(16, 92)
	pSub.Size = UDim2.new(1, -32, 0, 30)
	pSub.BackgroundTransparency = 1
	pSub.Font = Enum.Font.Gotham
	pSub.TextSize = 12
	pSub.TextColor3 = Color3.fromRGB(190, 210, 230)
	pSub.TextWrapped = true
	pSub.Text = "Подготовка боекомплекта из хранилища TC и инвентаря"
	pSub.Parent = pFrame

	State.alarmFrame = aFrame
	State.alarmBodyLabel = aBody
	State.alarmTimerLabel = aTimer
	State.prepOverlayFrame = pFrame
	State.prepTimerLabel = pTimer

	screenGui.Parent = playerGui
end

RaidGui.createRaidGui = createRaidGui

return RaidGui
