--!strict
-- UI строительства: панель действий, меню построек, тост обратной связи.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Defenses = require(ReplicatedStorage.Shared.configs.Defenses)
local Net = require(ReplicatedStorage.Shared.Net)
local State = require(script.Parent.BuildState)
local BuildQueries = require(script.Parent.BuildQueries)
type BuildingControllerApi = State.BuildingControllerApi

local COLOR_BTN_DEFAULT = State.COLOR_BTN_DEFAULT
local COLOR_BTN_SELECTED = State.COLOR_BTN_SELECTED
local COLOR_STROKE_DEFAULT = State.COLOR_STROKE_DEFAULT
local COLOR_STROKE_SELECTED = State.COLOR_STROKE_SELECTED
local COLOR_ACTION_ACTIVE = State.COLOR_ACTION_ACTIVE
local COLOR_DEMOLISH_ACTIVE = State.COLOR_DEMOLISH_ACTIVE
local COLOR_ACTION_IDLE = State.COLOR_ACTION_IDLE
local pieceButtons = State.pieceButtons
local getLocalBaseTier = BuildQueries.getLocalBaseTier
local computeLocalDefenseCapacity = BuildQueries.computeLocalDefenseCapacity
local getSelectedMapKey = BuildQueries.getSelectedMapKey
local getSelectedPieceType = BuildQueries.getSelectedPieceType
local isRepairHammerActive = BuildQueries.isRepairHammerActive
local isHammerModeActive = BuildQueries.isHammerModeActive
local isDemolishSubModeActive = BuildQueries.isDemolishSubModeActive
local formatCostText = BuildQueries.formatCostText
local canAffordPiece = BuildQueries.canAffordPiece

local BuildUI = {}

-- API BuildingController приходит через Bind (прямой require дал бы цикл).
local BuildingController: BuildingControllerApi = nil :: any

function BuildUI.Bind(controller: BuildingControllerApi)
	BuildingController = controller
end

local function updateBuildUiVisuals()
	local canBuild = BuildingController.CanBuild()
	local inBase = BuildingController.IsBaseMode()
	local buildActive = BuildingController.IsBuildMode()
	local hammerActive = buildActive and isHammerModeActive()

	if State.baseActionBar then
		State.baseActionBar.Visible = canBuild
	end
	if State.baseTierBadge then
		local tier = getLocalBaseTier()
		State.baseTierBadge.Visible = inBase
		State.baseTierBadge.Text = string.format("Base: Tier %d", tier)
		State.baseTierBadge.BackgroundColor3 = if tier >= 3
			then Color3.fromRGB(45, 115, 155)
			elseif tier == 2 then Color3.fromRGB(150, 110, 40)
			elseif tier == 1 then Color3.fromRGB(52, 125, 72)
			else Color3.fromRGB(125, 52, 52)
	end
	if State.mapCycleBtn then
		State.mapCycleBtn.Visible = inBase
		local mapKey = getSelectedMapKey()
		local maps =
			Config.Maps :: { [string]: { Key: string, Name: string, PlaceId: number, RequiredBaseTier: number } }
		local mapCfg = maps[mapKey]
		local reqTier = if mapCfg ~= nil then mapCfg.RequiredBaseTier else 1
		local unlocked = getLocalBaseTier() >= reqTier
		State.mapCycleBtn.Text = string.format("Map: T%d", reqTier)
		State.mapCycleBtn.BackgroundColor3 = if unlocked
			then Color3.fromRGB(48, 86, 125)
			else Color3.fromRGB(95, 52, 52)
	end
	if State.deployToMapBtn then
		State.deployToMapBtn.Visible = inBase
	end
	if State.buildToggleBtn then
		local repairActive = buildActive and isRepairHammerActive()
		State.buildToggleBtn.BackgroundColor3 = if hammerActive
			then COLOR_ACTION_ACTIVE
			elseif buildActive then COLOR_STROKE_SELECTED
			else Color3.fromRGB(55, 110, 165)
		State.buildToggleBtn.Text = if repairActive
			then "Repair [B]"
			elseif hammerActive then "Hammer [B]"
			elseif buildActive then "Build: ON [B]"
			else "Build [B]"
	end
	if State.buildMenuFrame then
		State.buildMenuFrame.Visible = canBuild and buildActive
	end

	local selectedType = getSelectedPieceType()
	local selectedCfgGlobal = BuildingConfig.Pieces[selectedType]
	local defUsed, defMax = computeLocalDefenseCapacity()
	local selectedDefCfg = Defenses.Get(selectedType)

	if State.defenseCapacityBadge then
		local showBadge = inBase or State.toolMode == "DefenseItem" or (buildActive and selectedDefCfg ~= nil)
		State.defenseCapacityBadge.Visible = showBadge
		State.defenseCapacityBadge.Text = string.format("Защита: %d / %d очков", defUsed, defMax)
		local wouldExceed = selectedDefCfg ~= nil and (defUsed + selectedDefCfg.CapacityCost) > defMax
		State.defenseCapacityBadge.BackgroundColor3 = if wouldExceed or defUsed >= defMax
			then Color3.fromRGB(155, 52, 52)
			elseif defUsed >= math.floor(defMax * 0.8) then Color3.fromRGB(165, 115, 40)
			else Color3.fromRGB(48, 95, 72)
	end

	for _, item in pieceButtons do
		local isSelected = (item.PieceType == selectedType)
		item.Button.BackgroundColor3 = if isSelected then COLOR_BTN_SELECTED else COLOR_BTN_DEFAULT
		item.Stroke.Color = if isSelected then COLOR_STROKE_SELECTED else COLOR_STROKE_DEFAULT
		item.Stroke.Thickness = if isSelected then 2 else 1.2
		local pieceCfg = BuildingConfig.Pieces[item.PieceType]
		if pieceCfg then
			item.CostLabel.TextColor3 = if canAffordPiece(item.PieceType, pieceCfg)
				then Color3.fromRGB(145, 225, 150)
				else Color3.fromRGB(235, 115, 115)
		end
	end

	if State.statusInfoLabel then
		if hammerActive then
			local defaultHint = if isRepairHammerActive()
				then "Repair Hammer: LMB Repair (+25% HP from TC)"
				else "Hammer: LMB Upgrade/Repair | RMB Demolish"
			State.statusInfoLabel.Text = if #State.hammerStatusMessage > 0
				then State.hammerStatusMessage
				else defaultHint
			State.statusInfoLabel.TextColor3 = if State.hammerStatusValid
				then Color3.fromRGB(255, 215, 105)
				else Color3.fromRGB(235, 110, 110)
		else
			local selectedCfg = selectedCfgGlobal
			if selectedCfg then
				local affordable = canAffordPiece(selectedType, selectedCfg)
				local costText = if State.toolMode == "DefenseItem" and selectedDefCfg ~= nil
					then string.format("1x %s (+%d оч.)", selectedCfg.Name, selectedDefCfg.CapacityCost)
					elseif State.toolMode == "DefenseItem" then string.format("1x %s", selectedCfg.Name)
					elseif selectedDefCfg ~= nil then string.format(
						"%s (+%d оч.)",
						formatCostText(selectedCfg.Cost),
						selectedDefCfg.CapacityCost
					)
					else formatCostText(selectedCfg.Cost)
				if #State.previewStatusMessage > 0 and not State.previewPlaceable then
					State.statusInfoLabel.Text = string.format("%s | %s", selectedCfg.Name, State.previewStatusMessage)
					State.statusInfoLabel.TextColor3 = Color3.fromRGB(235, 110, 110)
				else
					State.statusInfoLabel.Text = string.format("%s | Cost: %s", selectedCfg.Name, costText)
					State.statusInfoLabel.TextColor3 = if affordable
						then Color3.fromRGB(140, 235, 145)
						else Color3.fromRGB(235, 110, 110)
				end
			end
		end
	end

	if State.rotButton then
		State.rotButton.Text = string.format("Rot: %d deg [R]", State.currentYawDeg)
	end
	local demolishActive = isDemolishSubModeActive()
	if State.upgradeToggleBtn then
		State.upgradeToggleBtn.BackgroundColor3 = if hammerActive and not demolishActive
			then COLOR_ACTION_ACTIVE
			else COLOR_ACTION_IDLE
	end
	if State.demolishToggleBtn then
		State.demolishToggleBtn.BackgroundColor3 = if demolishActive then COLOR_DEMOLISH_ACTIVE else COLOR_ACTION_IDLE
	end
end

local function createBuildingGui()
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	local existing = playerGui:FindFirstChild("BuildingGui")
	if existing then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "BuildingGui"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 12

	local actionBar = Instance.new("Frame")
	actionBar.Name = "BaseActionBar"
	actionBar.AnchorPoint = Vector2.new(1, 0)
	actionBar.Position = UDim2.new(1, -16, 0, 16)
	actionBar.Size = UDim2.fromOffset(700, 40)
	actionBar.BackgroundTransparency = 1
	actionBar.Visible = BuildingController.CanBuild()
	actionBar.Parent = screenGui

	local barLayout = Instance.new("UIListLayout")
	barLayout.FillDirection = Enum.FillDirection.Horizontal
	barLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	barLayout.Padding = UDim.new(0, 8)
	barLayout.SortOrder = Enum.SortOrder.LayoutOrder
	barLayout.Parent = actionBar

	local defBadge = Instance.new("TextLabel")
	defBadge.Name = "DefenseCapacityBadge"
	defBadge.LayoutOrder = -1
	defBadge.Size = UDim2.fromOffset(162, 38)
	defBadge.BackgroundColor3 = Color3.fromRGB(48, 95, 72)
	defBadge.BorderSizePixel = 0
	defBadge.Font = Enum.Font.GothamBold
	defBadge.TextSize = 12
	defBadge.TextColor3 = Color3.new(1, 1, 1)
	defBadge.Text = "Защита: 0 / 60 очков"
	defBadge.Visible = BuildingController.IsBaseMode()
	defBadge.Parent = actionBar
	local defCorner = Instance.new("UICorner")
	defCorner.CornerRadius = UDim.new(0, 8)
	defCorner.Parent = defBadge

	local tierLbl = Instance.new("TextLabel")
	tierLbl.Name = "BaseTierBadge"
	tierLbl.LayoutOrder = 0
	tierLbl.Size = UDim2.fromOffset(102, 38)
	tierLbl.BackgroundColor3 = Color3.fromRGB(125, 52, 52)
	tierLbl.BorderSizePixel = 0
	tierLbl.Font = Enum.Font.GothamBold
	tierLbl.TextSize = 13
	tierLbl.TextColor3 = Color3.new(1, 1, 1)
	tierLbl.Text = "Base: Tier 0"
	tierLbl.Visible = BuildingController.IsBaseMode()
	tierLbl.Parent = actionBar
	local tierCorner = Instance.new("UICorner")
	tierCorner.CornerRadius = UDim.new(0, 8)
	tierCorner.Parent = tierLbl

	local function makeTopBtn(name: string, order: number, w: number, bg: Color3, text: string): TextButton
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.LayoutOrder = order
		btn.Size = UDim2.fromOffset(w, 38)
		btn.BackgroundColor3 = bg
		btn.BorderSizePixel = 0
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 13
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Text = text
		btn.Parent = actionBar
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 8)
		c.Parent = btn
		return btn
	end

	local buildBtn = makeTopBtn("BuildToggleButton", 1, 114, Color3.fromRGB(55, 110, 165), "Build [B]")
	buildBtn.Activated:Connect(function()
		BuildingController.SetBuildMode(not BuildingController.IsBuildMode())
	end)

	local mapBtn = makeTopBtn("MapCycleButton", 2, 86, Color3.fromRGB(48, 86, 125), "Map: T1")
	mapBtn.Visible = BuildingController.IsBaseMode()
	mapBtn.Activated:Connect(function()
		local order = Config.MapOrder :: { string }
		State.selectedMapIndex = (State.selectedMapIndex % #order) + 1
		updateBuildUiVisuals()
	end)

	local deployBtn = makeTopBtn("DeployButton", 3, 156, Color3.fromRGB(55, 155, 85), "Deploy to PvP Map")
	deployBtn.Visible = BuildingController.IsBaseMode()
	deployBtn.Activated:Connect(function()
		if BuildingController.IsBaseMode() then
			Net.GetEvent(Net.Events.RequestReturnToMap):FireServer(getSelectedMapKey())
		end
	end)

	local toast = Instance.new("TextLabel")
	toast.Name = "BuildFeedbackToast"
	toast.AnchorPoint = Vector2.new(0.5, 0)
	toast.Position = UDim2.new(0.5, 0, 0, 20)
	toast.Size = UDim2.fromOffset(520, 36)
	toast.BackgroundColor3 = Color3.fromRGB(165, 45, 45)
	toast.BackgroundTransparency = 0.08
	toast.BorderSizePixel = 0
	toast.Font = Enum.Font.GothamBold
	toast.TextSize = 14
	toast.TextColor3 = Color3.new(1, 1, 1)
	toast.Text = ""
	toast.Visible = false
	toast.Parent = screenGui
	local toastCorner = Instance.new("UICorner")
	toastCorner.CornerRadius = UDim.new(0, 8)
	toastCorner.Parent = toast

	local menuFrame = Instance.new("Frame")
	menuFrame.Name = "BuildMenuFrame"
	menuFrame.AnchorPoint = Vector2.new(0.5, 1)
	menuFrame.Position = UDim2.new(0.5, 0, 1, -110)
	menuFrame.Size = UDim2.fromOffset(860, 200)
	menuFrame.BackgroundColor3 = Color3.fromRGB(18, 18, 24)
	menuFrame.BackgroundTransparency = 0.12
	menuFrame.BorderSizePixel = 0
	menuFrame.Visible = false
	menuFrame.Parent = screenGui

	local menuCorner = Instance.new("UICorner")
	menuCorner.CornerRadius = UDim.new(0, 10)
	menuCorner.Parent = menuFrame
	local menuStroke = Instance.new("UIStroke")
	menuStroke.Color = Color3.fromRGB(85, 85, 98)
	menuStroke.Thickness = 1.5
	menuStroke.Parent = menuFrame

	local piecesGridFrame = Instance.new("Frame")
	piecesGridFrame.Name = "PiecesGrid"
	piecesGridFrame.Position = UDim2.fromOffset(10, 8)
	piecesGridFrame.Size = UDim2.new(1, -20, 0, 130)
	piecesGridFrame.BackgroundTransparency = 1
	piecesGridFrame.Parent = menuFrame

	local piecesGrid = Instance.new("UIGridLayout")
	piecesGrid.CellSize = UDim2.fromOffset(98, 40)
	piecesGrid.CellPadding = UDim2.fromOffset(6, 5)
	piecesGrid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	piecesGrid.SortOrder = Enum.SortOrder.LayoutOrder
	piecesGrid.Parent = piecesGridFrame

	table.clear(pieceButtons)
	for index, pieceType in BuildingConfig.PieceOrder do
		local pieceCfg = BuildingConfig.Pieces[pieceType]
		local btn = Instance.new("TextButton")
		btn.Name = string.format("Piece_%s", pieceType)
		btn.LayoutOrder = index
		btn.BackgroundColor3 = COLOR_BTN_DEFAULT
		btn.BorderSizePixel = 0
		btn.Text = ""
		btn.Parent = piecesGridFrame
		local btnCorner = Instance.new("UICorner")
		btnCorner.CornerRadius = UDim.new(0, 7)
		btnCorner.Parent = btn
		local btnStroke = Instance.new("UIStroke")
		btnStroke.Color = COLOR_STROKE_DEFAULT
		btnStroke.Thickness = 1.2
		btnStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		btnStroke.Parent = btn

		local nameLabel = Instance.new("TextLabel")
		nameLabel.Name = "NameLabel"
		nameLabel.Position = UDim2.fromOffset(4, 3)
		nameLabel.Size = UDim2.new(1, -8, 0, 18)
		nameLabel.BackgroundTransparency = 1
		nameLabel.Font = Enum.Font.GothamBold
		nameLabel.TextSize = 10
		nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
		nameLabel.TextColor3 = Color3.fromRGB(240, 240, 246)
		local tierTag = if pieceCfg and pieceCfg.RequiredBaseTier ~= nil
			then string.format(" [T%d]", pieceCfg.RequiredBaseTier)
			else ""
		nameLabel.Text = (if pieceCfg then pieceCfg.Name else pieceType) .. tierTag
		nameLabel.Parent = btn

		local costLabel = Instance.new("TextLabel")
		costLabel.Name = "CostLabel"
		costLabel.Position = UDim2.fromOffset(4, 22)
		costLabel.Size = UDim2.new(1, -8, 0, 16)
		costLabel.BackgroundTransparency = 1
		costLabel.Font = Enum.Font.GothamMedium
		costLabel.TextSize = 10
		costLabel.TextTruncate = Enum.TextTruncate.AtEnd
		costLabel.TextColor3 = Color3.fromRGB(165, 215, 165)
		costLabel.Text = if pieceCfg then formatCostText(pieceCfg.Cost) else ""
		costLabel.Parent = btn

		btn.Activated:Connect(function()
			State.selectedPieceIndex = index
			State.upgradeModeToggle = false
			State.demolishModeToggle = false
			if State.toolMode == "Hammer" then
				State.toolMode = "None"
				State.manualBuildMode = true
			end
			updateBuildUiVisuals()
		end)

		table.insert(pieceButtons, { PieceType = pieceType, Button = btn, Stroke = btnStroke, CostLabel = costLabel })
	end

	local statusRow = Instance.new("Frame")
	statusRow.Name = "StatusRow"
	statusRow.Position = UDim2.fromOffset(10, 142)
	statusRow.Size = UDim2.new(1, -20, 0, 28)
	statusRow.BackgroundTransparency = 1
	statusRow.Parent = menuFrame

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "StatusInfo"
	statusLabel.Position = UDim2.fromOffset(2, 0)
	statusLabel.Size = UDim2.fromScale(0.50, 1)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = Enum.Font.GothamBold
	statusLabel.TextSize = 12
	statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
	statusLabel.TextColor3 = Color3.fromRGB(140, 235, 145)
	statusLabel.TextXAlignment = Enum.TextXAlignment.Left
	statusLabel.Text = ""
	statusLabel.Parent = statusRow

	local function makeActionBtn(name: string, xScale: number, w: number, text: string): TextButton
		local b = Instance.new("TextButton")
		b.Name = name
		b.Position = UDim2.new(xScale, 0, 0, 1)
		b.Size = UDim2.fromOffset(w, 26)
		b.BackgroundColor3 = COLOR_ACTION_IDLE
		b.BorderSizePixel = 0
		b.Font = Enum.Font.GothamBold
		b.TextSize = 11
		b.TextColor3 = Color3.new(1, 1, 1)
		b.Text = text
		b.Parent = statusRow
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 6)
		c.Parent = b
		return b
	end

	local rotBtn = makeActionBtn("RotateButton", 0.51, 112, "Rot: 0 deg [R]")
	rotBtn.Activated:Connect(function()
		State.currentRotStep = (State.currentRotStep + 1) % 12
		State.currentYawDeg = (State.currentYawDeg + 30) % 360
		updateBuildUiVisuals()
	end)

	local upgBtn = makeActionBtn("UpgradeButton", 0.68, 110, "Hammer [G]")
	upgBtn.Activated:Connect(function()
		State.upgradeModeToggle = not State.upgradeModeToggle
		if State.upgradeModeToggle then
			State.demolishModeToggle = false
		elseif State.toolMode == "Hammer" then
			State.toolMode = "None"
			State.manualBuildMode = true
		end
		updateBuildUiVisuals()
	end)

	local demBtn = makeActionBtn("DemolishButton", 0.85, 96, "Demolish")
	demBtn.Activated:Connect(function()
		State.demolishModeToggle = not State.demolishModeToggle
		if State.demolishModeToggle then
			State.upgradeModeToggle = false
		end
		updateBuildUiVisuals()
	end)

	local hintLabel = Instance.new("TextLabel")
	hintLabel.Name = "ControlsHint"
	hintLabel.AnchorPoint = Vector2.new(0, 1)
	hintLabel.Position = UDim2.new(0, 10, 1, -6)
	hintLabel.Size = UDim2.new(1, -20, 0, 16)
	hintLabel.BackgroundTransparency = 1
	hintLabel.Font = Enum.Font.Gotham
	hintLabel.TextSize = 11
	hintLabel.TextColor3 = Color3.fromRGB(185, 185, 200)
	hintLabel.Text = "[Z/X] Piece | [R] Rotate | [G/Hammer] LMB Upgrade / RMB Demolish | [LMB] Place | [B] Exit"
	hintLabel.Parent = menuFrame

	local highlight = Instance.new("Highlight")
	highlight.Name = "BuildTargetHighlight"
	highlight.FillTransparency = 0.65
	highlight.OutlineTransparency = 0.05
	highlight.Enabled = false
	highlight.Parent = screenGui

	State.baseActionBar = actionBar
	State.baseTierBadge = tierLbl
	State.defenseCapacityBadge = defBadge
	State.mapCycleBtn = mapBtn
	State.buildToggleBtn = buildBtn
	State.deployToMapBtn = deployBtn
	State.feedbackToastLabel = toast
	State.buildMenuFrame = menuFrame
	State.statusInfoLabel = statusLabel
	State.rotButton = rotBtn
	State.upgradeToggleBtn = upgBtn
	State.demolishToggleBtn = demBtn
	State.targetHighlight = highlight

	screenGui.Parent = playerGui
end

local function onBuildFeedback(payloadAny: any)
	if type(payloadAny) ~= "table" then
		return
	end
	local msg = payloadAny.Message
	if typeof(msg) ~= "string" or #msg == 0 then
		return
	end
	local success = payloadAny.Success == true
	if State.feedbackToastLabel then
		State.feedbackToken += 1
		local myToken = State.feedbackToken
		State.feedbackToastLabel.Text = msg
		State.feedbackToastLabel.BackgroundColor3 = if success
			then Color3.fromRGB(45, 135, 72)
			else Color3.fromRGB(165, 45, 45)
		State.feedbackToastLabel.Visible = true
		task.delay(3.5, function()
			if State.feedbackToken == myToken and State.feedbackToastLabel then
				State.feedbackToastLabel.Visible = false
			end
		end)
	end
	updateBuildUiVisuals()
end

BuildUI.updateBuildUiVisuals = updateBuildUiVisuals
BuildUI.createBuildingGui = createBuildingGui
BuildUI.onBuildFeedback = onBuildFeedback

return BuildUI
