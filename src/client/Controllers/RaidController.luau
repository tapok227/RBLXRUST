--!strict
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local Explosives = require(ReplicatedStorage.Shared.configs.Explosives)
local Net = require(ReplicatedStorage.Shared.Net)
local HotbarController = require(script.Parent.HotbarController)
local InventoryController = require(script.Parent.InventoryController)
local InventoryUIController = require(script.Parent.InventoryUIController)
local CraftingController = require(script.Parent.CraftingController)
local LootController = require(script.Parent.LootController)
local BuildingController = require(script.Parent.BuildingController)
local BlueprintController = require(script.Parent.BlueprintController)
local RecyclerController = require(script.Parent.RecyclerController)
local State = require(script.Parent.Raid.RaidState)
local RaidTargets = require(script.Parent.Raid.RaidTargets)
local RaidGui = require(script.Parent.Raid.RaidGui)
local RaidEvents = require(script.Parent.Raid.RaidEvents)

type RaidHudState = Types.RaidHudState

local getLocalBaseTier = RaidTargets.getLocalBaseTier
local clearTargetRows = RaidTargets.clearTargetRows
local updateRefreshButtonsVisual = RaidTargets.updateRefreshButtonsVisual
local createRaidGui = RaidGui.createRaidGui
local onRaidListSync = RaidEvents.onRaidListSync
local onRaidHudSync = RaidEvents.onRaidHudSync
local onRaidReportNotify = RaidEvents.onRaidReportNotify
local onRaidAlarmNotify = RaidEvents.onRaidAlarmNotify

local PLACE_RAY_DISTANCE = 60

local PLACE_COOLDOWN = 0.4

local TERMINAL_MAX_DISTANCE = 20

local isSelectionOpen = false

local lastPlaceTime = 0

local isInitialized = false

local boundPrompts: { [ProximityPrompt]: boolean } = {}

local watchedTerminals: { [Instance]: boolean } = {}

local RaidController = {}

local function isAnyModalUiOpen(): boolean
	return isSelectionOpen
		or InventoryUIController.IsOpen()
		or CraftingController.IsOpen()
		or LootController.IsOpen()
		or BlueprintController.IsOpen()
		or RecyclerController.IsOpen()
end

local function findRaidPieceFromInstance(inst: Instance?): (Model?, string?)
	local structuresFolder = Workspace:FindFirstChild("RaidTargetStructures")
	if not structuresFolder or not inst or not inst:IsDescendantOf(structuresFolder) then
		return nil, nil
	end

	local current: Instance? = inst
	while current and current.Parent ~= structuresFolder do
		current = current.Parent
	end

	if not current or not current:IsA("Model") then
		return nil, nil
	end

	local uid = current:GetAttribute("RaidPieceUid")
	if typeof(uid) ~= "string" or #uid == 0 then
		return nil, nil
	end

	return current, uid
end

local function tryPlaceExplosive()
	if BuildingController.IsBuildMode() or isAnyModalUiOpen() then
		return
	end

	local selectedSlot = HotbarController.GetSelectedSlot()
	local equippedItem = InventoryController.GetSlot(selectedSlot)
	if equippedItem == nil or Explosives[equippedItem.Id] == nil then
		return
	end

	local now = os.clock()
	if (now - lastPlaceTime) < PLACE_COOLDOWN then
		return
	end

	local localPlayer = Players.LocalPlayer
	local camera = Workspace.CurrentCamera
	if not localPlayer or not camera then
		return
	end

	local character = localPlayer.Character
	local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not hrp or not hrp:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return
	end

	local mouseLoc = UserInputService:GetMouseLocation()
	local unitRay = camera:ViewportPointToRay(mouseLoc.X, mouseLoc.Y)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	if character then
		params.FilterDescendantsInstances = { character }
	end

	local result = Workspace:Raycast(unitRay.Origin, unitRay.Direction * PLACE_RAY_DISTANCE, params)
	if not result then
		return
	end

	local pieceModel, targetUid = findRaidPieceFromInstance(result.Instance)
	if not pieceModel or not targetUid then
		return
	end

	if (hrp.Position - result.Position).Magnitude > Types.MAX_EXPLOSIVE_PLACE_DISTANCE then
		return
	end

	lastPlaceTime = now
	local explosionRequest: Types.ExplosionRequest = {
		TargetUid = targetUid,
		HitPosition = result.Position,
	}
	Net.GetEvent(Net.Events.PlaceExplosiveRequest):FireServer(explosionRequest)
end

local function bindPrompt(prompt: ProximityPrompt)
	if boundPrompts[prompt] then
		return
	end
	boundPrompts[prompt] = true

	prompt.Triggered:Connect(function(triggeringPlayer: Player)
		if triggeringPlayer == Players.LocalPlayer then
			RaidController.OpenTargetList()
		end
	end)
end

local function watchTerminal(terminal: Instance)
	if watchedTerminals[terminal] then
		return
	end
	watchedTerminals[terminal] = true
	for _, desc in terminal:GetDescendants() do
		if desc:IsA("ProximityPrompt") then
			bindPrompt(desc)
		end
	end
	terminal.DescendantAdded:Connect(function(desc: Instance)
		if desc:IsA("ProximityPrompt") then
			bindPrompt(desc)
		end
	end)
end

local function findNearestTerminalPos(hrpPos: Vector3): Vector3?
	local candidates: { Instance } = {}
	local direct = Workspace:FindFirstChild("RaidTerminal")
	if direct ~= nil then
		table.insert(candidates, direct)
	end
	for _, tagged in CollectionService:GetTagged("RaidTerminal") do
		table.insert(candidates, tagged)
	end
	local deep = Workspace:FindFirstChild("RaidTerminal", true)
	if deep ~= nil then
		table.insert(candidates, deep)
	end

	local bestPos: Vector3? = nil
	local bestDist = math.huge
	for _, inst in candidates do
		local pos: Vector3? = nil
		if inst:IsA("Model") then
			pos = if inst.PrimaryPart then inst.PrimaryPart.Position else inst:GetPivot().Position
		elseif inst:IsA("BasePart") then
			pos = inst.Position
		end
		if pos ~= nil then
			local d = (hrpPos - pos).Magnitude
			if d < bestDist then
				bestDist = d
				bestPos = pos
			end
		end
	end
	return bestPos
end

function RaidController.IsInRaid(): boolean
	return State.currentHudState ~= nil and State.currentHudState.Active
end

function RaidController.IsSelectionOpen(): boolean
	return isSelectionOpen
end

function RaidController.GetHudState(): RaidHudState?
	if State.currentHudState == nil then
		return nil
	end
	return table.clone(State.currentHudState)
end

function RaidController.OpenTargetList()
	isSelectionOpen = true
	State.selectedTierFilter = math.clamp(getLocalBaseTier(), 1, 3)
	local localPlayer = Players.LocalPlayer
	if localPlayer then
		localPlayer:SetAttribute("RaidSelectOpen", true)
	end
	if State.playerTierBadgeLabel then
		State.playerTierBadgeLabel.Text = string.format("Your Base: Tier %d", getLocalBaseTier())
	end
	if State.selectFrame then
		State.selectFrame.Visible = true
	end
	if State.selectStatusLabel then
		State.selectStatusLabel.Text = "Scouting 3 raid targets..."
	end
	clearTargetRows()
	updateRefreshButtonsVisual()
	Net.GetEvent(Net.Events.RaidListRequest):FireServer(State.selectedTierFilter)
end

function RaidController.CloseTargetList()
	isSelectionOpen = false
	local localPlayer = Players.LocalPlayer
	if localPlayer then
		localPlayer:SetAttribute("RaidSelectOpen", false)
	end
	if State.selectFrame then
		State.selectFrame.Visible = false
	end
end

function RaidController.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	createRaidGui()

	for _, desc in Workspace:GetDescendants() do
		if desc.Name == "RaidTerminal" or CollectionService:HasTag(desc, "RaidTerminal") then
			watchTerminal(desc)
		end
	end
	Workspace.DescendantAdded:Connect(function(desc: Instance)
		if desc.Name == "RaidTerminal" or CollectionService:HasTag(desc, "RaidTerminal") then
			watchTerminal(desc)
		end
	end)
	CollectionService:GetInstanceAddedSignal("RaidTerminal"):Connect(function(inst: Instance)
		if inst:IsDescendantOf(Workspace) then
			watchTerminal(inst)
		end
	end)

	Net.GetEvent(Net.Events.RaidListSync).OnClientEvent:Connect(onRaidListSync)
	Net.GetEvent(Net.Events.RaidHudSync).OnClientEvent:Connect(onRaidHudSync)
	Net.GetEvent(Net.Events.RaidReportNotify).OnClientEvent:Connect(onRaidReportNotify)
	Net.GetEvent(Net.Events.RaidAlarmNotify).OnClientEvent:Connect(onRaidAlarmNotify)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape and isSelectionOpen then
			RaidController.CloseTargetList()
			return
		end
		if gameProcessedEvent then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			tryPlaceExplosive()
		end
	end)

	local lastTimerTick = 0
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if State.activeAlarmRaidId ~= nil and State.alarmFrame and State.alarmFrame.Visible then
			local rem = State.activeAlarmExpiresAt - now
			if rem <= 0 then
				State.activeAlarmRaidId = nil
				State.activeAlarmExpiresAt = 0
				State.alarmFrame.Visible = false
			elseif State.alarmTimerLabel then
				State.alarmTimerLabel.Text = string.format("Осталось времени: %dс", math.ceil(rem))
			end
		end
		if State.activePrepEndsAt > 0 and State.prepOverlayFrame and State.prepOverlayFrame.Visible then
			local prepRem = State.activePrepEndsAt - now
			if prepRem <= 0 then
				State.activePrepEndsAt = 0
				State.prepOverlayFrame.Visible = false
			elseif State.prepTimerLabel then
				State.prepTimerLabel.Text =
					string.format("Телепортация к TC через %dс...", math.ceil(prepRem))
			end
		end

		if not isSelectionOpen then
			return
		end
		if (now - lastTimerTick) >= 1.0 then
			lastTimerTick = now
			updateRefreshButtonsVisual()
		end
		local localPlayer = Players.LocalPlayer
		local character = if localPlayer then localPlayer.Character else nil
		local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if not hrp or not hrp:IsA("BasePart") then
			RaidController.CloseTargetList()
			return
		end

		local termPos = findNearestTerminalPos(hrp.Position)
		if termPos == nil or (hrp.Position - termPos).Magnitude > TERMINAL_MAX_DISTANCE then
			RaidController.CloseTargetList()
		end
	end)
end

RaidTargets.Bind(RaidController)
RaidGui.Bind(RaidController)

return RaidController
