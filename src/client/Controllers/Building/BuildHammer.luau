--!strict
-- Молоток (улучшение/снос/ремонт) и клик постройки.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Net = require(ReplicatedStorage.Shared.Net)
local State = require(script.Parent.BuildState)
local BuildQueries = require(script.Parent.BuildQueries)
local BuildUI = require(script.Parent.BuildUI)
type BuildingControllerApi = State.BuildingControllerApi

local isAnyModalUiOpen = BuildQueries.isAnyModalUiOpen
local getSelectedPieceType = BuildQueries.getSelectedPieceType
local isRepairHammerActive = BuildQueries.isRepairHammerActive
local isHammerModeActive = BuildQueries.isHammerModeActive
local isDemolishSubModeActive = BuildQueries.isDemolishSubModeActive
local formatCostText = BuildQueries.formatCostText
local canAffordCost = BuildQueries.canAffordCost
local clearTargetHighlight = BuildQueries.clearTargetHighlight
local raycastStructureUnderCursor = BuildQueries.raycastStructureUnderCursor
local getRemainingRaidBlockSeconds = BuildQueries.getRemainingRaidBlockSeconds
local updateBuildUiVisuals = BuildUI.updateBuildUiVisuals

local BuildHammer = {}

-- API BuildingController приходит через Bind (прямой require дал бы цикл).
local BuildingController: BuildingControllerApi = nil :: any

function BuildHammer.Bind(controller: BuildingControllerApi)
	BuildingController = controller
end

local function handleHammerAction(forceDemolish: boolean)
	local localPlayer = Players.LocalPlayer
	local character = if localPlayer then localPlayer.Character else nil
	local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not localPlayer or not hrp or not hrp:IsA("BasePart") then
		return
	end

	local hoveredModel, uid, pieceType, tier = raycastStructureUnderCursor()
	if not hoveredModel or uid == nil or pieceType == nil or tier == nil then
		return
	end
	local isQaTarget = isRepairHammerActive() and hoveredModel:GetAttribute("IsQaRepairTarget") == true
	if not isQaTarget and hoveredModel:GetAttribute("OwnerUserId") ~= localPlayer.UserId then
		return
	end
	if (hrp.Position - hoveredModel:GetPivot().Position).Magnitude > BuildingConfig.MaxBuildDistance then
		return
	end

	if isRepairHammerActive() then
		if forceDemolish or getRemainingRaidBlockSeconds(hoveredModel) > 0 then
			return
		end
		local hpAttr = hoveredModel:GetAttribute("Health") or hoveredModel:GetAttribute("Hp")
		local maxHpAttr = hoveredModel:GetAttribute("MaxHealth") or hoveredModel:GetAttribute("MaxHp")
		local hp = if typeof(hpAttr) == "number" then math.floor(hpAttr + 0.5) else 0
		local maxHp = if typeof(maxHpAttr) == "number" then math.floor(maxHpAttr + 0.5) else 1
		if hp < maxHp then
			Net.GetEvent(Net.Events.BuildRepairRequest):FireServer(uid)
		end
		return
	end

	if forceDemolish or isDemolishSubModeActive() then
		Net.GetEvent(Net.Events.BuildDemolishRequest):FireServer(uid)
		return
	end

	local pieceCfg = BuildingConfig.Pieces[pieceType]
	if not pieceCfg or getRemainingRaidBlockSeconds(hoveredModel) > 0 then
		return
	end

	local hpAttr = hoveredModel:GetAttribute("Health") or hoveredModel:GetAttribute("Hp")
	local maxHpAttr = hoveredModel:GetAttribute("MaxHealth") or hoveredModel:GetAttribute("MaxHp")
	local hp = if typeof(hpAttr) == "number" then math.floor(hpAttr + 0.5) else 0
	local maxHp = if typeof(maxHpAttr) == "number" then math.floor(maxHpAttr + 0.5) else 1
	local nextTier = if pieceCfg.Upgradeable then BuildingConfig.GetNextTier(tier) else nil

	if hp < maxHp and (not pieceCfg.Upgradeable or nextTier == nil) then
		Net.GetEvent(Net.Events.BuildRepairRequest):FireServer(uid)
		return
	end

	if not pieceCfg.Upgradeable then
		return
	end

	local nextTierCfg = if nextTier ~= nil then BuildingConfig.Tiers[nextTier] else nil
	if
		nextTier == nil
		or nextTierCfg == nil
		or nextTierCfg.UpgradeCost == nil
		or not canAffordCost(nextTierCfg.UpgradeCost)
	then
		return
	end
	Net.GetEvent(Net.Events.BuildUpgradeRequest):FireServer(uid, nextTier)
end

local function handleBuildLeftClick()
	if not BuildingController.IsBuildMode() or isAnyModalUiOpen() then
		return
	end
	if isHammerModeActive() then
		handleHammerAction(false)
		return
	end
	if State.previewPlaceable and State.previewCFrame ~= nil then
		local selectedType = getSelectedPieceType()
		Net.GetEvent(Net.Events.BuildPlaceRequest):FireServer(
			selectedType,
			State.previewCFrame,
			State.previewParentUid,
			State.previewSocketId,
			State.previewRotStep,
			State.previewMountSurface
		)
	end
end

local function updateHammerHover()
	if State.ghostModel then
		State.ghostModel.Parent = nil
	end
	State.previewCFrame = nil
	State.previewPlaceable = false

	local localPlayer = Players.LocalPlayer
	local character = if localPlayer then localPlayer.Character else nil
	local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local hoveredModel, _, pieceType, tier = raycastStructureUnderCursor()

	if
		not hoveredModel
		or not State.targetHighlight
		or pieceType == nil
		or tier == nil
		or not localPlayer
		or not hrp
		or not hrp:IsA("BasePart")
	then
		clearTargetHighlight()
		State.hammerStatusMessage = "Hammer: LMB Upgrade | RMB Demolish"
		State.hammerStatusValid = true
		updateBuildUiVisuals()
		return
	end

	local isQaTarget = isRepairHammerActive() and hoveredModel:GetAttribute("IsQaRepairTarget") == true
	local isOwner = isQaTarget or hoveredModel:GetAttribute("OwnerUserId") == localPlayer.UserId
	local inRange = (hrp.Position - hoveredModel:GetPivot().Position).Magnitude <= BuildingConfig.MaxBuildDistance
	local pieceCfg = BuildingConfig.Pieces[pieceType]
	local pieceName = if pieceCfg then pieceCfg.Name else pieceType
	local hpAttr = hoveredModel:GetAttribute("Health") or hoveredModel:GetAttribute("Hp")
	local maxHpAttr = hoveredModel:GetAttribute("MaxHealth") or hoveredModel:GetAttribute("MaxHp")
	local hp = if typeof(hpAttr) == "number" then math.max(0, math.floor(hpAttr + 0.5)) else 0
	local maxHp = if typeof(maxHpAttr) == "number" then math.max(1, math.floor(maxHpAttr + 0.5)) else 1

	State.targetHighlight.Adornee = hoveredModel
	State.targetHighlight.Enabled = true

	if not isOwner or not inRange then
		State.targetHighlight.OutlineColor = Color3.fromRGB(255, 75, 75)
		State.targetHighlight.FillColor = Color3.fromRGB(235, 65, 65)
		State.hammerStatusMessage = if not isOwner
			then string.format("%s | Not your structure", pieceName)
			else string.format("%s | Too far (>%d studs)", pieceName, BuildingConfig.MaxBuildDistance)
		State.hammerStatusValid = false
		updateBuildUiVisuals()
		return
	end

	if isRepairHammerActive() then
		local raidBlockRemaining = getRemainingRaidBlockSeconds(hoveredModel)
		if hp >= maxHp then
			State.targetHighlight.OutlineColor = Color3.fromRGB(160, 160, 175)
			State.targetHighlight.FillColor = Color3.fromRGB(120, 120, 135)
			State.hammerStatusMessage = string.format("%s (%d/%d HP) | Целый", pieceName, hp, maxHp)
			State.hammerStatusValid = true
		elseif raidBlockRemaining > 0 then
			State.targetHighlight.OutlineColor = Color3.fromRGB(255, 75, 75)
			State.targetHighlight.FillColor = Color3.fromRGB(235, 65, 65)
			State.hammerStatusMessage = string.format(
				"%s (%d/%d HP) | Ремонт заблок.: %ds",
				pieceName,
				hp,
				maxHp,
				math.ceil(raidBlockRemaining)
			)
			State.hammerStatusValid = false
		else
			State.targetHighlight.OutlineColor = Color3.fromRGB(95, 235, 125)
			State.targetHighlight.FillColor = Color3.fromRGB(70, 200, 110)
			State.hammerStatusMessage =
				string.format("Repair Hammer: %s (%d/%d HP) [LMB +25%% из TC]", pieceName, hp, maxHp)
			State.hammerStatusValid = true
		end
		updateBuildUiVisuals()
		return
	end

	if isDemolishSubModeActive() then
		State.targetHighlight.OutlineColor = Color3.fromRGB(255, 85, 85)
		State.targetHighlight.FillColor = Color3.fromRGB(235, 65, 65)
		State.hammerStatusMessage = string.format("Demolish: %s (%d/%d HP) [LMB/RMB]", pieceName, hp, maxHp)
		State.hammerStatusValid = true
		updateBuildUiVisuals()
		return
	end

	if not pieceCfg or not pieceCfg.Upgradeable then
		local raidBlockRemaining = getRemainingRaidBlockSeconds(hoveredModel)
		if hp < maxHp then
			if raidBlockRemaining > 0 then
				State.targetHighlight.OutlineColor = Color3.fromRGB(255, 75, 75)
				State.targetHighlight.FillColor = Color3.fromRGB(235, 65, 65)
				State.hammerStatusMessage = string.format(
					"%s (%d/%d HP) | Raid Blocked: %ds",
					pieceName,
					hp,
					maxHp,
					math.ceil(raidBlockRemaining)
				)
				State.hammerStatusValid = false
			else
				State.targetHighlight.OutlineColor = Color3.fromRGB(95, 235, 125)
				State.targetHighlight.FillColor = Color3.fromRGB(70, 200, 110)
				State.hammerStatusMessage =
					string.format("Repair: %s (%d/%d HP) [LMB Repair | RMB Remove]", pieceName, hp, maxHp)
				State.hammerStatusValid = true
			end
		else
			State.targetHighlight.OutlineColor = Color3.fromRGB(160, 160, 175)
			State.targetHighlight.FillColor = Color3.fromRGB(120, 120, 135)
			State.hammerStatusMessage = string.format("%s (%d/%d HP) | RMB Remove", pieceName, hp, maxHp)
			State.hammerStatusValid = true
		end
		updateBuildUiVisuals()
		return
	end

	local nextTier = BuildingConfig.GetNextTier(tier)
	if nextTier == nil then
		local raidBlockRemaining = getRemainingRaidBlockSeconds(hoveredModel)
		if hp < maxHp and raidBlockRemaining <= 0 then
			State.targetHighlight.OutlineColor = Color3.fromRGB(95, 235, 125)
			State.targetHighlight.FillColor = Color3.fromRGB(70, 200, 110)
			State.hammerStatusMessage =
				string.format("Repair: %s [Armored] (%d/%d HP) [LMB Repair]", pieceName, hp, maxHp)
			State.hammerStatusValid = true
		else
			State.targetHighlight.OutlineColor = Color3.fromRGB(85, 195, 255)
			State.targetHighlight.FillColor = Color3.fromRGB(70, 165, 235)
			State.hammerStatusMessage = string.format("%s [Armored] (%d/%d HP) | Max Tier", pieceName, hp, maxHp)
			State.hammerStatusValid = true
		end
		updateBuildUiVisuals()
		return
	end

	local raidBlockRemaining = getRemainingRaidBlockSeconds(hoveredModel)
	if raidBlockRemaining > 0 then
		State.targetHighlight.OutlineColor = Color3.fromRGB(255, 75, 75)
		State.targetHighlight.FillColor = Color3.fromRGB(235, 65, 65)
		State.hammerStatusMessage =
			string.format("%s (%d/%d HP) | Raid Blocked: %ds", pieceName, hp, maxHp, math.ceil(raidBlockRemaining))
		State.hammerStatusValid = false
		updateBuildUiVisuals()
		return
	end

	local currentTierCfg = BuildingConfig.Tiers[tier]
	local nextTierCfg = BuildingConfig.Tiers[nextTier]
	local costText = if nextTierCfg and nextTierCfg.UpgradeCost then formatCostText(nextTierCfg.UpgradeCost) else ""
	local affordable = if nextTierCfg and nextTierCfg.UpgradeCost then canAffordCost(nextTierCfg.UpgradeCost) else false

	State.targetHighlight.OutlineColor = if affordable
		then Color3.fromRGB(95, 235, 125)
		else Color3.fromRGB(255, 130, 65)
	State.targetHighlight.FillColor = if affordable then Color3.fromRGB(255, 195, 60) else Color3.fromRGB(220, 90, 50)
	State.hammerStatusMessage = string.format(
		"%s [%s -> %s] (%d/%d HP) | Cost: %s",
		pieceName,
		if currentTierCfg then currentTierCfg.Name else tier,
		if nextTierCfg then nextTierCfg.Name else nextTier,
		hp,
		maxHp,
		costText
	)
	State.hammerStatusValid = affordable
	updateBuildUiVisuals()
end

BuildHammer.handleHammerAction = handleHammerAction
BuildHammer.handleBuildLeftClick = handleBuildLeftClick
BuildHammer.updateHammerHover = updateHammerHover

return BuildHammer
