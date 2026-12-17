--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Defenses = require(ReplicatedStorage.Shared.configs.Defenses)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local Net = require(ReplicatedStorage.Shared.Net)
local HotbarController = require(script.Parent.HotbarController)
local InventoryController = require(script.Parent.InventoryController)
local Types = require(ReplicatedStorage.Shared.Types)
local State = require(script.Parent.Building.BuildState)
local BuildQueries = require(script.Parent.Building.BuildQueries)
local BuildUI = require(script.Parent.Building.BuildUI)
local BuildHammer = require(script.Parent.Building.BuildHammer)
local BuildPreview = require(script.Parent.Building.BuildPreview)

type BuildTier = Types.BuildTier
type SavedBuildPiece = Types.SavedBuildPiece
type DefenseMountSurface = Types.DefenseMountSurface

local refreshPreviewRaycastFilter = BuildQueries.refreshPreviewRaycastFilter
local isAnyModalUiOpen = BuildQueries.isAnyModalUiOpen
local isRepairHammerActive = BuildQueries.isRepairHammerActive
local isHammerModeActive = BuildQueries.isHammerModeActive
local clearTargetHighlight = BuildQueries.clearTargetHighlight
local updateBuildUiVisuals = BuildUI.updateBuildUiVisuals
local createBuildingGui = BuildUI.createBuildingGui
local onBuildFeedback = BuildUI.onBuildFeedback
local handleHammerAction = BuildHammer.handleHammerAction
local handleBuildLeftClick = BuildHammer.handleBuildLeftClick
local updatePreviewAndHighlight = BuildPreview.updatePreviewAndHighlight

local isInitialized = false

local BuildingController = {}

local function onBaseStateSync(piecesAny: any)
	local parsed: { SavedBuildPiece } = {}
	if type(piecesAny) == "table" then
		for _, item in piecesAny do
			if
				type(item) == "table"
				and type(item.Uid) == "string"
				and type(item.PieceType) == "string"
				and type(item.Tier) == "string"
				and type(item.RotY) == "number"
				and type(item.Hp) == "number"
			then
				local parentUid = if type(item.ParentUid) == "string"
					then item.ParentUid
					elseif type(item.AnchorUid) == "string" then item.AnchorUid
					else nil
				table.insert(parsed, {
					Uid = item.Uid,
					PieceType = BuildingGeometry.CanonicalPieceType(item.PieceType),
					Tier = item.Tier :: BuildTier,
					PosX = if type(item.PosX) == "number" then item.PosX else 0,
					PosY = if type(item.PosY) == "number" then item.PosY else 0,
					PosZ = if type(item.PosZ) == "number" then item.PosZ else 0,
					RotY = item.RotY,
					ParentUid = parentUid,
					AnchorUid = parentUid,
					SocketId = if type(item.SocketId) == "string" then item.SocketId else nil,
					MountSurface = if item.MountSurface == "Floor"
							or item.MountSurface == "Wall"
							or item.MountSurface == "Ceiling"
						then item.MountSurface :: DefenseMountSurface
						else nil,
					Hp = item.Hp,
					LastDamagedAt = if type(item.LastDamagedAt) == "number" then item.LastDamagedAt else nil,
					Storage = if type(item.Storage) == "table" then item.Storage else nil,
				})
			end
		end
	end
	State.savedPieces = parsed
	updateBuildUiVisuals()
end

local function syncModeFromEquippedTool()
	if not BuildingController.CanBuild() then
		State.toolMode = "None"
		State.manualBuildMode = false
		State.upgradeModeToggle = false
		State.demolishModeToggle = false
		updateBuildUiVisuals()
		return
	end

	local selectedSlot = HotbarController.GetSelectedSlot()
	local equipped = InventoryController.GetSlot(selectedSlot)
	local itemId = if equipped ~= nil and equipped.Count > 0 then equipped.Id else ""

	if itemId == "building_plan" then
		State.toolMode = "Build"
		State.upgradeModeToggle = false
		State.demolishModeToggle = false
	elseif itemId == "hammer" then
		State.toolMode = "Hammer"
		State.upgradeModeToggle = true
		State.demolishModeToggle = false
	elseif itemId == "repair_hammer" then
		State.toolMode = "RepairHammer"
		State.upgradeModeToggle = false
		State.demolishModeToggle = false
	elseif Defenses.Get(itemId) ~= nil or itemId == "research_table" then
		State.toolMode = "DefenseItem"
		State.upgradeModeToggle = false
		State.demolishModeToggle = false
		local orderIdx = table.find(BuildingConfig.PieceOrder, BuildingGeometry.CanonicalPieceType(itemId))
		if orderIdx ~= nil then
			State.selectedPieceIndex = orderIdx
		end
	elseif State.toolMode ~= "None" then
		State.toolMode = "None"
		State.manualBuildMode = false
		State.upgradeModeToggle = false
		State.demolishModeToggle = false
	end

	if not BuildingController.IsBuildMode() then
		State.previewCFrame = nil
		State.previewPlaceable = false
		if State.ghostModel then
			State.ghostModel.Parent = nil
		end
		clearTargetHighlight()
	end
	updateBuildUiVisuals()
end

function BuildingController.IsBaseMode(): boolean
	if Workspace:GetAttribute("RaidServerMode") == true then
		return false
	end
	local localPlayer = Players.LocalPlayer
	if localPlayer ~= nil and localPlayer:GetAttribute("InRaid") == true then
		return false
	end
	return game.PlaceId == Config.Places.PlayerBase
		or (RunService:IsStudio() and Workspace:GetAttribute("ForceBaseMode") == true)
end

function BuildingController.CanBuild(): boolean
	return true
end

function BuildingController.IsBuildMode(): boolean
	return BuildingController.CanBuild() and (State.toolMode ~= "None" or State.manualBuildMode)
end

function BuildingController.SetBuildMode(enabled: boolean)
	if enabled and not BuildingController.CanBuild() then
		return
	end
	State.manualBuildMode = enabled
	if not enabled then
		State.toolMode = "None"
		State.upgradeModeToggle = false
		State.demolishModeToggle = false
		State.previewCFrame = nil
		State.previewParentUid = nil
		State.previewSocketId = nil
		State.previewPlaceable = false
		if State.ghostModel then
			State.ghostModel.Parent = nil
		end
		clearTargetHighlight()
	else
		if State.toolMode == "Hammer" or State.toolMode == "RepairHammer" then
			State.toolMode = "None"
		end
		State.upgradeModeToggle = false
		State.demolishModeToggle = false
	end
	updateBuildUiVisuals()
end

function BuildingController.GetPieces(): { SavedBuildPiece }
	return table.clone(State.savedPieces)
end

function BuildingController.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	createBuildingGui()
	refreshPreviewRaycastFilter()
	updateBuildUiVisuals()

	Net.GetEvent(Net.Events.BaseStateSync).OnClientEvent:Connect(onBaseStateSync)
	Net.GetEvent(Net.Events.BuildFeedback).OnClientEvent:Connect(onBuildFeedback)
	InventoryController.OnChanged(syncModeFromEquippedTool)
	HotbarController.SelectionChanged:Connect(syncModeFromEquippedTool)

	local localPlayer = Players.LocalPlayer
	if localPlayer ~= nil then
		localPlayer:GetAttributeChangedSignal("InRaid"):Connect(function()
			refreshPreviewRaycastFilter()
			syncModeFromEquippedTool()
		end)
		localPlayer:GetAttributeChangedSignal("BaseTier"):Connect(updateBuildUiVisuals)
		localPlayer:GetAttributeChangedSignal("IsCreativeMode"):Connect(updateBuildUiVisuals)
		localPlayer.CharacterAdded:Connect(function()
			refreshPreviewRaycastFilter()
		end)
		localPlayer.CharacterRemoving:Connect(function()
			refreshPreviewRaycastFilter()
		end)
	end
	Workspace.ChildAdded:Connect(function(child: Instance)
		if child.Name == "RaidOutpostZone" then
			refreshPreviewRaycastFilter()
		end
	end)
	Workspace:GetAttributeChangedSignal("RaidServerMode"):Connect(function()
		refreshPreviewRaycastFilter()
		syncModeFromEquippedTool()
	end)
	if RunService:IsStudio() then
		Workspace:GetAttributeChangedSignal("ForceBaseMode"):Connect(updateBuildUiVisuals)
	end

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.B and not gameProcessedEvent then
			if BuildingController.CanBuild() then
				BuildingController.SetBuildMode(not BuildingController.IsBuildMode())
			end
			return
		end
		if not BuildingController.IsBuildMode() then
			return
		end

		if input.KeyCode == Enum.KeyCode.R and not gameProcessedEvent then
			State.currentRotStep = (State.currentRotStep + 1) % 12
			State.currentYawDeg = (State.currentYawDeg + 30) % 360
			updateBuildUiVisuals()
		elseif (input.KeyCode == Enum.KeyCode.Z or input.KeyCode == Enum.KeyCode.X) and not gameProcessedEvent then
			local total = #BuildingConfig.PieceOrder
			local delta = if input.KeyCode == Enum.KeyCode.Z then -2 else 0
			State.selectedPieceIndex = ((State.selectedPieceIndex + delta) % total) + 1
			State.upgradeModeToggle = false
			State.demolishModeToggle = false
			if State.toolMode == "Hammer" then
				State.toolMode = "None"
				State.manualBuildMode = true
			end
			updateBuildUiVisuals()
		elseif input.KeyCode == Enum.KeyCode.G then
			updateBuildUiVisuals()
		elseif input.UserInputType == Enum.UserInputType.MouseButton1 and not gameProcessedEvent then
			handleBuildLeftClick()
		elseif
			input.UserInputType == Enum.UserInputType.MouseButton2
			and isHammerModeActive()
			and not isRepairHammerActive()
			and not isAnyModalUiOpen()
		then
			handleHammerAction(true)
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.G and BuildingController.IsBuildMode() then
			updateBuildUiVisuals()
		end
	end)

	RunService.RenderStepped:Connect(updatePreviewAndHighlight)
end

BuildUI.Bind(BuildingController)
BuildHammer.Bind(BuildingController)
BuildPreview.Bind(BuildingController)

return BuildingController
