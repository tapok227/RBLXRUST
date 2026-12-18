--!strict
-- HUD боя: прицел, хитмаркер, трассеры, разведение прицела.
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local State = require(script.Parent.CombatState)

local TRACER_DURATION = State.TRACER_DURATION
local HITMARKER_DURATION = State.HITMARKER_DURATION
local crosshairLines = State.crosshairLines
local hitmarkerBars = State.hitmarkerBars

local CombatHud = {}

local function createCrosshairGui()
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("CrosshairGui")
	if existing then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "CrosshairGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local container = Instance.new("Frame")
	container.Name = "CrosshairContainer"
	container.AnchorPoint = Vector2.new(0.5, 0.5)
	container.Position = UDim2.fromScale(0.5, 0.5)
	container.Size = UDim2.fromOffset(24, 24)
	container.BackgroundTransparency = 1
	container.Parent = screenGui

	local centerDot = Instance.new("Frame")
	centerDot.Name = "CenterDot"
	centerDot.AnchorPoint = Vector2.new(0.5, 0.5)
	centerDot.Position = UDim2.fromScale(0.5, 0.5)
	centerDot.Size = UDim2.fromOffset(4, 4)
	centerDot.BackgroundColor3 = Color3.new(1, 1, 1)
	centerDot.BackgroundTransparency = 0.1
	centerDot.BorderSizePixel = 0
	centerDot.Parent = container

	local lineSpecs = {
		{ Name = "Top", Pos = UDim2.new(0.5, 0, 0.5, -7), Size = UDim2.fromOffset(2, 6) },
		{ Name = "Bottom", Pos = UDim2.new(0.5, 0, 0.5, 7), Size = UDim2.fromOffset(2, 6) },
		{ Name = "Left", Pos = UDim2.new(0.5, -7, 0.5, 0), Size = UDim2.fromOffset(6, 2) },
		{ Name = "Right", Pos = UDim2.new(0.5, 7, 0.5, 0), Size = UDim2.fromOffset(6, 2) },
	}

	table.clear(crosshairLines)
	crosshairLines.Center = centerDot
	for _, spec in lineSpecs do
		local line = Instance.new("Frame")
		line.Name = spec.Name
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.Position = spec.Pos
		line.Size = spec.Size
		line.BackgroundColor3 = Color3.new(1, 1, 1)
		line.BackgroundTransparency = 0.25
		line.BorderSizePixel = 0
		line.Parent = container
		crosshairLines[spec.Name] = line
	end

	local hitFrame = Instance.new("Frame")
	hitFrame.Name = "Hitmarker"
	hitFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	hitFrame.Position = UDim2.fromScale(0.5, 0.5)
	hitFrame.Size = UDim2.fromOffset(24, 24)
	hitFrame.BackgroundTransparency = 1
	hitFrame.Visible = false
	hitFrame.Parent = container

	table.clear(hitmarkerBars)
	local barSpecs = {
		{ Name = "TopLeft", Pos = UDim2.new(0.5, -6, 0.5, -6), Rot = 45 },
		{ Name = "TopRight", Pos = UDim2.new(0.5, 6, 0.5, -6), Rot = -45 },
		{ Name = "BottomLeft", Pos = UDim2.new(0.5, -6, 0.5, 6), Rot = -45 },
		{ Name = "BottomRight", Pos = UDim2.new(0.5, 6, 0.5, 6), Rot = 45 },
	}

	for _, spec in barSpecs do
		local bar = Instance.new("Frame")
		bar.Name = spec.Name
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Position = spec.Pos
		bar.Size = UDim2.fromOffset(2, 7)
		bar.Rotation = spec.Rot
		bar.BackgroundColor3 = Color3.new(1, 1, 1)
		bar.BorderSizePixel = 0
		bar.Parent = hitFrame
		table.insert(hitmarkerBars, bar)
	end

	local drawBg = Instance.new("Frame")
	drawBg.Name = "BowDrawBarBg"
	drawBg.AnchorPoint = Vector2.new(0.5, 0.5)
	drawBg.Position = UDim2.new(0.5, 0, 0.5, 22)
	drawBg.Size = UDim2.fromOffset(52, 5)
	drawBg.BackgroundColor3 = Color3.fromRGB(18, 20, 26)
	drawBg.BackgroundTransparency = 0.25
	drawBg.BorderSizePixel = 0
	drawBg.Visible = false
	drawBg.Parent = container

	local drawFill = Instance.new("Frame")
	drawFill.Name = "BowDrawBarFill"
	drawFill.Size = UDim2.fromScale(0, 1)
	drawFill.BackgroundColor3 = Color3.fromRGB(160, 160, 170)
	drawFill.BorderSizePixel = 0
	drawFill.Parent = drawBg

	State.crosshairContainer = container
	State.hitmarkerContainer = hitFrame
	State.bowDrawBarBg = drawBg
	State.bowDrawBarFill = drawFill
	screenGui.Parent = playerGui
end

local function flashHitmarker(isHeadshot: boolean)
	if not State.hitmarkerContainer then
		return
	end

	State.hitmarkerToken += 1
	local myToken = State.hitmarkerToken

	local color = if isHeadshot then Color3.fromRGB(255, 65, 65) else Color3.new(1, 1, 1)
	for _, bar in hitmarkerBars do
		bar.BackgroundColor3 = color
	end
	State.hitmarkerContainer.Visible = true

	task.delay(HITMARKER_DURATION, function()
		if State.hitmarkerToken == myToken and State.hitmarkerContainer then
			State.hitmarkerContainer.Visible = false
		end
	end)
end

local function spawnTracer(startPos: Vector3, endPos: Vector3, isHeadshot: boolean)
	local delta = endPos - startPos
	local dist = delta.Magnitude
	if dist < 0.1 then
		return
	end

	local tracer = Instance.new("Part")
	tracer.Name = "WeaponTracer"
	tracer.Anchored = true
	tracer.CanCollide = false
	tracer.CanQuery = false
	tracer.CanTouch = false
	tracer.CastShadow = false
	tracer.Material = Enum.Material.Neon
	tracer.Color = if isHeadshot then Color3.fromRGB(255, 110, 60) else Color3.fromRGB(255, 235, 140)
	tracer.Transparency = 0.25
	tracer.Size = Vector3.new(0.12, 0.12, dist)
	tracer.CFrame = CFrame.lookAt(startPos, endPos) * CFrame.new(0, 0, -dist * 0.5)
	tracer.Parent = Workspace.CurrentCamera or Workspace

	local tween = TweenService:Create(
		tracer,
		TweenInfo.new(TRACER_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Transparency = 1 }
	)
	tween:Play()

	task.delay(TRACER_DURATION, function()
		if tracer.Parent then
			tracer:Destroy()
		end
	end)
end

local function updateCrosshairSpreadOffset(spreadDeg: number)
	local offset = math.floor(7 + spreadDeg * 2.4 + 0.5)
	if crosshairLines.Top then
		crosshairLines.Top.Position = UDim2.new(0.5, 0, 0.5, -offset)
	end
	if crosshairLines.Bottom then
		crosshairLines.Bottom.Position = UDim2.new(0.5, 0, 0.5, offset)
	end
	if crosshairLines.Left then
		crosshairLines.Left.Position = UDim2.new(0.5, -offset, 0.5, 0)
	end
	if crosshairLines.Right then
		crosshairLines.Right.Position = UDim2.new(0.5, offset, 0.5, 0)
	end
end

local crosshairVisible = true

-- Крестик (точка + 4 черты); хитмаркер и полоса лука в том же контейнере не трогаются.
local function setCrosshairVisible(visible: boolean)
	if visible == crosshairVisible then
		return
	end
	crosshairVisible = visible
	for _, frame in crosshairLines do
		frame.Visible = visible
	end
end

local function isCrosshairVisible(): boolean
	return crosshairVisible
end

-- Короткая строка состояния оружия под прицелом (перезарядка / примерный уровень магазина). seconds = nil — до замены.
local statusLabel: TextLabel? = nil
local statusToken = 0

local function getStatusLabel(): TextLabel?
	if statusLabel ~= nil and statusLabel.Parent ~= nil then
		return statusLabel
	end
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return nil
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "WeaponStatusGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	local label = Instance.new("TextLabel")
	label.Name = "Status"
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0.5, 48)
	label.Size = UDim2.fromOffset(260, 22)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 15
	label.TextColor3 = Color3.fromRGB(235, 235, 235)
	label.TextStrokeTransparency = 0.4
	label.Text = ""
	label.Visible = false
	label.Parent = screenGui
	screenGui.Parent = playerGui
	statusLabel = label
	return label
end

local function showWeaponStatus(text: string, seconds: number?)
	local label = getStatusLabel()
	if label == nil then
		return
	end
	statusToken += 1
	local token = statusToken
	label.Text = text
	label.Visible = text ~= ""
	if seconds ~= nil then
		task.delay(seconds, function()
			if statusToken == token then
				label.Visible = false
			end
		end)
	end
end

CombatHud.createCrosshairGui = createCrosshairGui
CombatHud.showWeaponStatus = showWeaponStatus
CombatHud.flashHitmarker = flashHitmarker
CombatHud.spawnTracer = spawnTracer
CombatHud.updateCrosshairSpreadOffset = updateCrosshairSpreadOffset
CombatHud.setCrosshairVisible = setCrosshairVisible
CombatHud.isCrosshairVisible = isCrosshairVisible

return CombatHud
