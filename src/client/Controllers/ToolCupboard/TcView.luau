--!strict
-- Отрисовка состояния шкафа (TC): защита, ресурсы, слоты, чертежи.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local InventoryController = require(script.Parent.Parent.InventoryController)
local State = require(script.Parent.TcState)

type Inventory = Types.Inventory
type ToolCupboardState = Types.ToolCupboardState

local COLOR_OK = State.COLOR_OK
local COLOR_WARN = State.COLOR_WARN
local COLOR_BAD = State.COLOR_BAD
local slotUIs = State.slotUIs
local depositButtons = State.depositButtons

local TcView = {}

local function formatProtectedTime(hours: number): string
	if hours <= 0 then
		return "0m"
	end
	local totalMinutes = math.floor(hours * 60 + 0.5)
	local h = math.floor(totalMinutes / 60)
	local m = totalMinutes % 60
	if h > 0 then
		return string.format("%dh %dm", h, m)
	end
	return string.format("%dm", m)
end

local function formatBlueprintCost(costMap: { [string]: number }?): string
	if costMap == nil then
		return "—"
	end
	local parts: { string } = {}
	for resId, amt in costMap do
		if amt > 0 then
			local itemCfg = Items[resId]
			local name = if itemCfg then itemCfg.Name else resId
			table.insert(parts, string.format("%d %s", amt, name))
		end
	end
	if #parts == 0 then
		return "—"
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

local function countInventoryResource(resourceId: string): (number, number?)
	local inv = InventoryController.GetInventory()
	local total = 0
	local firstSlot: number? = nil
	for i = 1, Types.INVENTORY_SIZE do
		local slot = inv[i]
		if slot ~= nil and slot.Id == resourceId and slot.Count > 0 then
			total += slot.Count
			if firstSlot == nil then
				firstSlot = i
			end
		end
	end
	return total, firstSlot
end

local function parseTcSlots(rawSlots: any): Inventory
	local slots: Inventory = {}
	if type(rawSlots) ~= "table" then
		return slots
	end
	local maxSlots = Config.Upkeep.TcStorageSlots
	for k, v in rawSlots do
		local index = if type(k) == "number" then k else tonumber(k)
		if
			index ~= nil
			and index >= 1
			and index <= maxSlots
			and index % 1 == 0
			and type(v) == "table"
			and type(v.Id) == "string"
			and type(v.Count) == "number"
			and v.Count > 0
		then
			slots[index] = {
				Id = v.Id :: string,
				Count = math.floor(v.Count :: number),
			}
		end
	end
	return slots
end

local function refreshUi()
	if not State.mainFrame then
		return
	end
	State.mainFrame.Visible = State.isOpen and State.currentState ~= nil
	if not State.isOpen or State.currentState == nil then
		return
	end

	local state = State.currentState :: ToolCupboardState
	if State.tierBadgeLabel then
		State.tierBadgeLabel.Text = string.format("Base Tier: Tier %d", state.BaseTier)
		State.tierBadgeLabel.TextColor3 = if state.BaseTier >= 3
			then Color3.fromRGB(110, 220, 255)
			elseif state.BaseTier == 2 then COLOR_WARN
			elseif state.BaseTier == 1 then COLOR_OK
			else COLOR_BAD
	end

	if State.statusBadgeLabel then
		if state.Status == "Protected" then
			State.statusBadgeLabel.Text = string.format("Protected (%s)", formatProtectedTime(state.ProtectedHours))
			State.statusBadgeLabel.TextColor3 = COLOR_OK
		else
			State.statusBadgeLabel.Text = "Decaying!"
			State.statusBadgeLabel.TextColor3 = COLOR_BAD
		end
	end

	if State.pathBadgeLabel then
		local badgeText = state.PathMessage
		if state.PathValid then
			State.pathBadgeLabel.Text = if badgeText ~= nil and #badgeText > 0
				then badgeText
				else "TC Protection: Valid (<= 2 layers)"
			State.pathBadgeLabel.TextColor3 = COLOR_OK
		else
			State.pathBadgeLabel.Text = if badgeText ~= nil and #badgeText > 0
				then badgeText
				else "TC Protection: > 2 layers"
			State.pathBadgeLabel.TextColor3 = COLOR_BAD
		end
	end

	if State.upkeepLabel then
		local parts: { string } = {}
		for _, resId in Config.Upkeep.AllowedResourceIds do
			local rate = state.HourlyUpkeep[resId] or 0
			local itemCfg = Items[resId]
			local name = if itemCfg then itemCfg.Name else resId
			table.insert(parts, string.format("%s: %d/h", name, rate))
		end
		State.upkeepLabel.Text = string.format("Upkeep: %s", table.concat(parts, " | "))
	end

	if State.defenseCapLabel then
		local used = state.DefenseUsed or 0
		local maxCap = state.DefenseMax or 60
		State.defenseCapLabel.Text = string.format("Защита базы: %d / %d очков", used, maxCap)
		State.defenseCapLabel.TextColor3 = if used >= maxCap
			then COLOR_BAD
			elseif used >= math.floor(maxCap * 0.8) then COLOR_WARN
			else COLOR_OK
	end

	local isUpkeepTab = (State.activeTab == "Upkeep")
	if State.upkeepTabFrame then
		State.upkeepTabFrame.Visible = isUpkeepTab
	end
	if State.blueprintsTabFrame then
		State.blueprintsTabFrame.Visible = not isUpkeepTab
	end
	if State.tabUpkeepBtn then
		State.tabUpkeepBtn.BackgroundColor3 = if isUpkeepTab
			then Color3.fromRGB(58, 96, 138)
			else Color3.fromRGB(34, 38, 46)
	end
	if State.tabBlueprintsBtn then
		State.tabBlueprintsBtn.BackgroundColor3 = if not isUpkeepTab
			then Color3.fromRGB(58, 96, 138)
			else Color3.fromRGB(34, 38, 46)
	end

	if State.blueprintsListFrame then
		for _, child in State.blueprintsListFrame:GetChildren() do
			if child:IsA("Frame") or child:IsA("TextLabel") then
				child:Destroy()
			end
		end
		local bps = state.Blueprints or {}
		local playerSlotIndex = 0
		for idx, bp in bps do
			if not bp.IsBuiltin then
				playerSlotIndex += 1
			end
			local capturedSlotIdx = playerSlotIndex
			local card = Instance.new("Frame")
			card.Name = string.format("BlueprintCard_%s", bp.Id)
			card.LayoutOrder = idx
			card.Size = UDim2.new(1, -8, 0, 92)
			card.BackgroundColor3 = if bp.IsBuiltin then Color3.fromRGB(28, 42, 58) else Color3.fromRGB(30, 34, 42)
			card.BorderSizePixel = 0
			card.Parent = State.blueprintsListFrame

			local cardCorner = Instance.new("UICorner")
			cardCorner.CornerRadius = UDim.new(0, 8)
			cardCorner.Parent = card

			local cardStroke = Instance.new("UIStroke")
			cardStroke.Color = if bp.IsBuiltin then Color3.fromRGB(85, 145, 215) else Color3.fromRGB(68, 76, 92)
			cardStroke.Thickness = 1.2
			cardStroke.Parent = card

			local titleLbl = Instance.new("TextLabel")
			titleLbl.Position = UDim2.fromOffset(10, 8)
			titleLbl.Size = UDim2.new(1, -20, 0, 20)
			titleLbl.BackgroundTransparency = 1
			titleLbl.Font = Enum.Font.GothamBold
			titleLbl.TextSize = 13
			titleLbl.TextXAlignment = Enum.TextXAlignment.Left
			titleLbl.TextColor3 = Color3.fromRGB(240, 244, 250)
			titleLbl.Text = if bp.IsBuiltin then string.format("[Шаблон] %s", bp.Name) else bp.Name
			titleLbl.Parent = card

			local infoLbl = Instance.new("TextLabel")
			infoLbl.Position = UDim2.fromOffset(10, 30)
			infoLbl.Size = UDim2.new(1, -20, 0, 20)
			infoLbl.BackgroundTransparency = 1
			infoLbl.Font = Enum.Font.GothamMedium
			infoLbl.TextSize = 11
			infoLbl.TextXAlignment = Enum.TextXAlignment.Left
			infoLbl.TextTruncate = Enum.TextTruncate.AtEnd
			infoLbl.TextColor3 = Color3.fromRGB(185, 198, 218)
			infoLbl.Text = if bp.HasData
				then string.format("Модулей: %d | Цена: %s", bp.PieceCount, formatBlueprintCost(bp.Cost))
				else "Пустой слот — сохраните текущую базу относительно TC"
			infoLbl.Parent = card

			if not bp.IsBuiltin then
				local saveBtn = Instance.new("TextButton")
				saveBtn.Name = "SaveButton"
				saveBtn.Position = UDim2.fromOffset(10, 56)
				saveBtn.Size = UDim2.fromOffset(170, 28)
				saveBtn.BackgroundColor3 = Color3.fromRGB(48, 108, 72)
				saveBtn.BorderSizePixel = 0
				saveBtn.Font = Enum.Font.GothamBold
				saveBtn.TextSize = 11
				saveBtn.TextColor3 = Color3.new(1, 1, 1)
				saveBtn.Text = if bp.HasData
					then "Перезаписать базу"
					else "Сохранить текущую базу"
				saveBtn.Parent = card
				local sc = Instance.new("UICorner")
				sc.CornerRadius = UDim.new(0, 6)
				sc.Parent = saveBtn
				saveBtn.Activated:Connect(function()
					Net.GetEvent(Net.Events.ToolCupboardAction):FireServer("SaveBlueprint", capturedSlotIdx)
				end)
			end

			local loadBtn = Instance.new("TextButton")
			loadBtn.Name = "LoadButton"
			loadBtn.AnchorPoint = Vector2.new(1, 0)
			loadBtn.Position = UDim2.new(1, -10, 0, 56)
			loadBtn.Size = UDim2.fromOffset(if bp.IsBuiltin then 210 else 170, 28)
			loadBtn.BackgroundColor3 = if bp.HasData then Color3.fromRGB(58, 118, 185) else Color3.fromRGB(45, 48, 56)
			loadBtn.BorderSizePixel = 0
			loadBtn.Font = Enum.Font.GothamBold
			loadBtn.TextSize = 11
			loadBtn.TextColor3 = if bp.HasData then Color3.new(1, 1, 1) else Color3.fromRGB(135, 140, 150)
			loadBtn.Text = if bp.IsBuiltin
				then "Построить шаблон 2x2"
				else "Загрузить планировку"
			loadBtn.Active = bp.HasData
			loadBtn.Parent = card
			local lc = Instance.new("UICorner")
			lc.CornerRadius = UDim.new(0, 6)
			lc.Parent = loadBtn
			loadBtn.Activated:Connect(function()
				if bp.HasData then
					Net.GetEvent(Net.Events.ToolCupboardAction):FireServer("LoadBlueprint", bp.Id)
				end
			end)
		end
	end

	for _, ui in slotUIs do
		local slot = state.Slots[ui.Index]
		if slot ~= nil and slot.Count > 0 then
			local itemCfg = Items[slot.Id]
			ui.NameLabel.Text = if itemCfg then itemCfg.Name else slot.Id
			ui.CountLabel.Text = string.format("x%d", slot.Count)
		else
			ui.NameLabel.Text = ""
			ui.CountLabel.Text = ""
		end
	end

	for _, dep in depositButtons do
		local total, _ = countInventoryResource(dep.ResourceId)
		local itemCfg = Items[dep.ResourceId]
		local label = if itemCfg then itemCfg.Name else dep.ResourceId
		dep.Button.Text = string.format("+ %s (%d)", label, total)
		dep.Button.BackgroundColor3 = if total > 0 then Color3.fromRGB(48, 88, 60) else Color3.fromRGB(40, 42, 48)
		dep.Button.TextColor3 = if total > 0 then Color3.new(1, 1, 1) else Color3.fromRGB(150, 155, 165)
	end

	if State.defenseLogListFrame then
		for _, child in State.defenseLogListFrame:GetChildren() do
			if child:IsA("Frame") or child:IsA("TextLabel") then
				child:Destroy()
			end
		end
		local logs = state.DefenseLogs
		if logs == nil or #logs == 0 then
			local emptyLbl = Instance.new("TextLabel")
			emptyLbl.Name = "EmptyLogsLabel"
			emptyLbl.Size = UDim2.new(1, -8, 0, 26)
			emptyLbl.BackgroundTransparency = 1
			emptyLbl.Font = Enum.Font.Gotham
			emptyLbl.TextSize = 11
			emptyLbl.TextColor3 = Color3.fromRGB(155, 165, 180)
			emptyLbl.Text =
				"Журнал обороны пуст (последние 5 атак появятся здесь)"
			emptyLbl.Parent = State.defenseLogListFrame
		else
			for i = #logs, 1, -1 do
				local entry = logs[i]
				local row = Instance.new("Frame")
				row.Name = string.format("DefenseLog_%d", i)
				row.LayoutOrder = #logs - i + 1
				row.Size = UDim2.new(1, -8, 0, 26)
				row.BackgroundColor3 = if entry.Defended then Color3.fromRGB(28, 52, 40) else Color3.fromRGB(58, 30, 32)
				row.BorderSizePixel = 0
				row.Parent = State.defenseLogListFrame

				local rCorner = Instance.new("UICorner")
				rCorner.CornerRadius = UDim.new(0, 5)
				rCorner.Parent = row

				local statusText = if entry.Defended then "DEFENDED" else "BREACHED"
				local rewardText = if entry.RewardScrap > 0
					then string.format("+%d Scrap", entry.RewardScrap)
					else "0 Scrap"
				local rowLbl = Instance.new("TextLabel")
				rowLbl.Size = UDim2.new(1, -12, 1, 0)
				rowLbl.Position = UDim2.fromOffset(6, 0)
				rowLbl.BackgroundTransparency = 1
				rowLbl.Font = Enum.Font.GothamMedium
				rowLbl.TextSize = 11
				rowLbl.TextXAlignment = Enum.TextXAlignment.Left
				rowLbl.TextTruncate = Enum.TextTruncate.AtEnd
				rowLbl.TextColor3 = if entry.Defended
					then Color3.fromRGB(170, 240, 185)
					else Color3.fromRGB(245, 175, 175)
				rowLbl.Text = string.format(
					"[%s] %s | Lives: %d/%d | %s",
					statusText,
					entry.RaiderName,
					entry.LivesSpent,
					entry.MaxLives,
					rewardText
				)
				rowLbl.Parent = row
			end
		end
	end
end

TcView.countInventoryResource = countInventoryResource
TcView.parseTcSlots = parseTcSlots
TcView.refreshUi = refreshUi

return TcView
