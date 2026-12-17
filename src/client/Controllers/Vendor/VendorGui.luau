--!strict
-- Построение окна торговца.
local Players = game:GetService("Players")

local State = require(script.Parent.VendorState)
type VendorControllerApi = State.VendorControllerApi

local COLOR_FEEDBACK_OK = State.COLOR_FEEDBACK_OK

local VendorGui = {}

-- API VendorController приходит через Bind (прямой require дал бы цикл).
local VendorController: VendorControllerApi = nil :: any

function VendorGui.Bind(controller: VendorControllerApi)
	VendorController = controller
end

local function createVendorGui()
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("VendorGui")
	if existing then
		existing:Destroy()
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "VendorGui"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 12

	local frame = Instance.new("Frame")
	frame.Name = "MainFrame"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(440, 520)
	frame.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
	frame.BackgroundTransparency = 0.06
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = screenGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(90, 94, 108)
	stroke.Thickness = 1.5
	stroke.Parent = frame

	local topBar = Instance.new("Frame")
	topBar.Name = "AccentBar"
	topBar.Size = UDim2.new(1, 0, 0, 5)
	topBar.BackgroundColor3 = Color3.fromRGB(220, 155, 55)
	topBar.BorderSizePixel = 0
	topBar.Parent = frame

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 12)
	barCorner.Parent = topBar

	local tLabel = Instance.new("TextLabel")
	tLabel.Name = "TitleLabel"
	tLabel.Position = UDim2.fromOffset(14, 12)
	tLabel.Size = UDim2.new(1, -150, 0, 24)
	tLabel.BackgroundTransparency = 1
	tLabel.Font = Enum.Font.GothamBold
	tLabel.TextSize = 18
	tLabel.TextColor3 = Color3.fromRGB(245, 246, 250)
	tLabel.TextXAlignment = Enum.TextXAlignment.Left
	tLabel.Text = "Vendor"
	tLabel.Parent = frame

	local rLabel = Instance.new("TextLabel")
	rLabel.Name = "RoleLabel"
	rLabel.Position = UDim2.fromOffset(14, 36)
	rLabel.Size = UDim2.new(1, -150, 0, 16)
	rLabel.BackgroundTransparency = 1
	rLabel.Font = Enum.Font.GothamMedium
	rLabel.TextSize = 12
	rLabel.TextColor3 = Color3.fromRGB(175, 180, 195)
	rLabel.TextXAlignment = Enum.TextXAlignment.Left
	rLabel.Text = ""
	rLabel.Parent = frame

	local sLabel = Instance.new("TextLabel")
	sLabel.Name = "ScrapLabel"
	sLabel.AnchorPoint = Vector2.new(1, 0)
	sLabel.Position = UDim2.new(1, -48, 0, 15)
	sLabel.Size = UDim2.fromOffset(105, 24)
	sLabel.BackgroundColor3 = Color3.fromRGB(36, 38, 46)
	sLabel.BorderSizePixel = 0
	sLabel.Font = Enum.Font.GothamBold
	sLabel.TextSize = 12
	sLabel.TextColor3 = Color3.fromRGB(240, 200, 95)
	sLabel.Text = "Scrap: 0"
	sLabel.Parent = frame

	local sCorner = Instance.new("UICorner")
	sCorner.CornerRadius = UDim.new(0, 6)
	sCorner.Parent = sLabel

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.new(1, -12, 0, 12)
	closeBtn.Size = UDim2.fromOffset(28, 28)
	closeBtn.BackgroundColor3 = Color3.fromRGB(160, 55, 55)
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
		VendorController.SetOpen(false)
	end)

	local list = Instance.new("ScrollingFrame")
	list.Name = "OfferList"
	list.Position = UDim2.fromOffset(12, 60)
	list.Size = UDim2.new(1, -24, 1, -108)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.fromOffset(0, 0)
	list.Parent = frame

	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 8)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = list

	local banner = Instance.new("Frame")
	banner.Name = "FeedbackBanner"
	banner.AnchorPoint = Vector2.new(0, 1)
	banner.Position = UDim2.new(0, 12, 1, -10)
	banner.Size = UDim2.new(1, -24, 0, 30)
	banner.BackgroundColor3 = COLOR_FEEDBACK_OK
	banner.BorderSizePixel = 0
	banner.Visible = false
	banner.Parent = frame

	local bannerCorner = Instance.new("UICorner")
	bannerCorner.CornerRadius = UDim.new(0, 6)
	bannerCorner.Parent = banner

	local fLabel = Instance.new("TextLabel")
	fLabel.Name = "FeedbackLabel"
	fLabel.Size = UDim2.fromScale(1, 1)
	fLabel.BackgroundTransparency = 1
	fLabel.Font = Enum.Font.GothamBold
	fLabel.TextSize = 12
	fLabel.TextColor3 = Color3.new(1, 1, 1)
	fLabel.Text = ""
	fLabel.Parent = banner

	State.mainFrame = frame
	State.accentBar = topBar
	State.titleLabel = tLabel
	State.roleLabel = rLabel
	State.scrapLabel = sLabel
	State.offerListFrame = list
	State.feedbackBanner = banner
	State.feedbackLabel = fLabel

	screenGui.Parent = playerGui
end

VendorGui.createVendorGui = createVendorGui

return VendorGui
