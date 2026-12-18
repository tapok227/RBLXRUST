--!strict
-- Запросы BuildingController: режимы, стоимость, призрак, локальные проверки сокетов, рейкасты.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Defenses = require(ReplicatedStorage.Shared.configs.Defenses)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local HotbarController = require(script.Parent.Parent.HotbarController)
local InventoryController = require(script.Parent.Parent.InventoryController)
local InventoryUIController = require(script.Parent.Parent.InventoryUIController)
local CraftingController = require(script.Parent.Parent.CraftingController)
local LootController = require(script.Parent.Parent.LootController)
local ToolCupboardController = require(script.Parent.Parent.ToolCupboardController)
local DefenseController = require(script.Parent.Parent.DefenseController)
local VendorController = require(script.Parent.Parent.VendorController)
local BlueprintController = require(script.Parent.Parent.BlueprintController)
local RecyclerController = require(script.Parent.Parent.RecyclerController)
local State = require(script.Parent.BuildState)

type BuildPieceType = Types.BuildPieceType
type BuildTier = Types.BuildTier
type BuildSocketDef = Types.BuildSocketDef
type DefenseMountSurface = Types.DefenseMountSurface

local SOCKET_OCCUPY_EPSILON = State.SOCKET_OCCUPY_EPSILON
local cachedPreviewRayParams = State.cachedPreviewRayParams
local cachedHammerRayParams = State.cachedHammerRayParams

local BuildQueries = {}

local function isInRaidMode(): boolean
	if Workspace:GetAttribute("RaidServerMode") == true then
		return true
	end
	local localPlayer = Players.LocalPlayer
	return localPlayer ~= nil and localPlayer:GetAttribute("InRaid") == true
end

local function getActiveStructuresFolder(): Instance?
	if isInRaidMode() then
		return Workspace:FindFirstChild("RaidOutpostStructures")
	end
	return Workspace:FindFirstChild("PlayerBaseStructures")
end

local function refreshPreviewRaycastFilter()
	local excludeList: { Instance } = {}
	local localPlayer = Players.LocalPlayer
	if localPlayer and localPlayer.Character then
		table.insert(excludeList, localPlayer.Character)
	end
	if State.ghostModel then
		table.insert(excludeList, State.ghostModel)
	end
	local outpostZone = Workspace:FindFirstChild("RaidOutpostZone")
	if outpostZone then
		table.insert(excludeList, outpostZone)
	end
	for _, tagged in CollectionService:GetTagged("RaidOutpostZone") do
		table.insert(excludeList, tagged)
	end
	State.cachedPreviewExcludes = excludeList
	cachedPreviewRayParams.FilterDescendantsInstances = excludeList
end

local function isAnyModalUiOpen(): boolean
	return InventoryUIController.IsOpen()
		or CraftingController.IsOpen()
		or LootController.IsOpen()
		or ToolCupboardController.IsOpen()
		or DefenseController.IsOpen()
		or VendorController.IsOpen()
		or BlueprintController.IsOpen()
		or RecyclerController.IsOpen()
end

local function getLocalBaseTier(): number
	local localPlayer = Players.LocalPlayer
	local attr = if localPlayer ~= nil then localPlayer:GetAttribute("BaseTier") else nil
	return if typeof(attr) == "number" then math.floor(attr) else 0
end

local function computeLocalDefenseCapacity(): (number, number)
	local used = 0
	for _, piece in State.savedPieces do
		local defCfg = Defenses.Get(BuildingGeometry.CanonicalPieceType(piece.PieceType))
		if defCfg ~= nil then
			used += defCfg.CapacityCost
		end
	end
	local maxCap = Defenses.GetCapacityLimit(getLocalBaseTier())
	return used, maxCap
end

local function getSelectedMapKey(): string
	local order = Config.MapOrder :: { string }
	return order[State.selectedMapIndex] or order[1] or "MainMap_Tier1"
end

local function getSelectedPieceType(): BuildPieceType
	return BuildingConfig.PieceOrder[State.selectedPieceIndex] or "foundation"
end

local function isRepairHammerActive(): boolean
	return State.toolMode == "RepairHammer"
end

local function isHammerModeActive(): boolean
	return State.toolMode == "Hammer"
		or State.toolMode == "RepairHammer"
		or State.upgradeModeToggle
		or State.demolishModeToggle
		or UserInputService:IsKeyDown(Enum.KeyCode.G)
end

local function isDemolishSubModeActive(): boolean
	return State.demolishModeToggle and not isRepairHammerActive() and not UserInputService:IsKeyDown(Enum.KeyCode.G)
end

local function formatCostText(costMap: { [string]: number }): string
	local parts: { string } = {}
	for itemId, count in costMap do
		local itemCfg = Items[itemId]
		table.insert(parts, string.format("%d %s", count, if itemCfg then itemCfg.Name else itemId))
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

local function countOwnedItem(itemId: string): number
	local inv = InventoryController.GetInventory()
	local total = 0
	for i = 1, Types.INVENTORY_SIZE do
		local slot = inv[i]
		if slot ~= nil and slot.Id == itemId then
			total += slot.Count
		end
	end
	return total
end

local function canAffordCost(costMap: { [string]: number }): boolean
	local localPlayer = Players.LocalPlayer
	if localPlayer ~= nil and localPlayer:GetAttribute("IsCreativeMode") == true then
		return true
	end
	for itemId, required in costMap do
		if countOwnedItem(itemId) < required then
			return false
		end
	end
	return true
end

local function canAffordPiece(pieceType: BuildPieceType, pieceCfg: Types.BuildPieceConfig): boolean
	if State.toolMode == "DefenseItem" then
		local equipped = InventoryController.GetSlot(HotbarController.GetSelectedSlot())
		if equipped ~= nil and equipped.Count > 0 and BuildingGeometry.CanonicalPieceType(equipped.Id) == pieceType then
			return true
		end
	end
	return canAffordCost(pieceCfg.Cost)
end

local function destroyGhostModel()
	if State.ghostModel then
		State.ghostModel:Destroy()
		State.ghostModel = nil
	end
	State.ghostPieceType = nil
	State.ghostMountSurface = nil
	refreshPreviewRaycastFilter()
end

local function ensureGhostModel(pieceType: BuildPieceType, mountSurface: DefenseMountSurface?): Model
	local canonical = BuildingGeometry.CanonicalPieceType(pieceType)
	if State.ghostModel and State.ghostPieceType == canonical and State.ghostMountSurface == mountSurface then
		return State.ghostModel
	end
	destroyGhostModel()
	local model = BuildingGeometry.CreateModel(
		canonical,
		CFrame.identity,
		true,
		string.format("ClientBuildPreview_%s", canonical),
		mountSurface
	)
	State.ghostModel = model
	State.ghostPieceType = canonical
	State.ghostMountSurface = mountSurface
	refreshPreviewRaycastFilter()
	return model
end

local function clearTargetHighlight()
	if State.targetHighlight then
		State.targetHighlight.Adornee = nil
		State.targetHighlight.Enabled = false
	end
end

local function collectPlayerStructureModels(): { Model }
	local models: { Model } = {}
	local localPlayer = Players.LocalPlayer
	local structuresFolder = getActiveStructuresFolder()
	if not localPlayer or not structuresFolder then
		return models
	end
	for _, child in structuresFolder:GetChildren() do
		if child:IsA("Model") and child:GetAttribute("OwnerUserId") == localPlayer.UserId then
			table.insert(models, child)
		end
	end
	return models
end

local function isSocketOccupiedLocally(
	parentModel: Model,
	parentType: BuildPieceType,
	parentCF: CFrame,
	socket: BuildSocketDef,
	childType: BuildPieceType,
	allModels: { Model },
	rotStepOverride: number?
): boolean
	if BuildingConfig.Pieces[childType] == nil then
		return true
	end
	local targetSlotKey = BuildingGeometry.GetSocketSlotKey(socket, childType, rotStepOverride)
	for _, otherModel in allModels do
		if otherModel ~= parentModel then
			local otherTypeAttr = otherModel:GetAttribute("PieceType")
			if typeof(otherTypeAttr) == "string" then
				local otherType = BuildingGeometry.CanonicalPieceType(otherTypeAttr)
				if BuildingGeometry.GetSocketSlotKey(socket, otherType, rotStepOverride) == targetSlotKey then
					local otherPos = otherModel:GetPivot().Position
					if
						BuildingGeometry.DoesPieceOccupySocket(
							parentType,
							parentCF,
							socket,
							otherType,
							otherPos,
							SOCKET_OCCUPY_EPSILON,
							rotStepOverride
						)
					then
						return true
					end
				end
			end
		end
	end
	return false
end

local function hasSupportingWallLocally(parentType: BuildPieceType, parentCF: CFrame, allModels: { Model }): boolean
	local parentCfg = BuildingConfig.Pieces[parentType]
	local wallYOffset = if parentCfg ~= nil and parentCfg.Category == "Foundation"
		then BuildingConfig.FoundationThickness
		else BuildingConfig.FloorThickness
	for _, socket in BuildingGeometry.GetPieceSockets(parentType) do
		if socket.Kind == "Edge" then
			local edgeWallPos = (parentCF * socket.LocalCFrame * CFrame.new(0, wallYOffset, 0)).Position
			for _, otherModel in allModels do
				local otherTypeAttr = otherModel:GetAttribute("PieceType")
				if typeof(otherTypeAttr) == "string" then
					local otherCanonical = BuildingGeometry.CanonicalPieceType(otherTypeAttr)
					if BuildingGeometry.IsFullHeightWall(otherCanonical) then
						if (otherModel:GetPivot().Position - edgeWallPos).Magnitude <= SOCKET_OCCUPY_EPSILON then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

local function getLowestFoundationYLocally(allModels: { Model }, fallbackY: number): number
	local minY: number? = nil
	for _, model in allModels do
		local pieceTypeAttr = model:GetAttribute("PieceType")
		if typeof(pieceTypeAttr) == "string" then
			local cfg = BuildingConfig.Pieces[pieceTypeAttr :: BuildPieceType]
			if cfg ~= nil and cfg.Category == "Foundation" then
				local y = model:GetPivot().Position.Y
				if minY == nil or y < minY then
					minY = y
				end
			end
		end
	end
	return minY or fallbackY
end

local function buildLocalWallCandidates(allModels: { Model }): { BuildingGeometry.ParallelWallCandidate }
	local candidates: { BuildingGeometry.ParallelWallCandidate } = {}
	local folder = getActiveStructuresFolder()
	local sourceList = if folder then folder:GetChildren() else allModels
	for _, child in sourceList do
		if child:IsA("Model") then
			local pieceTypeAttr = child:GetAttribute("PieceType")
			if typeof(pieceTypeAttr) == "string" then
				table.insert(candidates, {
					PieceType = BuildingGeometry.CanonicalPieceType(pieceTypeAttr),
					CFrame = child:GetPivot(),
				})
			end
		end
	end
	return candidates
end

local function raycastStructureUnderCursor(): (Model?, string?, BuildPieceType?, BuildTier?)
	local structuresFolder = getActiveStructuresFolder()
	local qaFolder = if isRepairHammerActive() then Workspace:FindFirstChild("QA_TestArena") else nil
	local camera = Workspace.CurrentCamera
	if (not structuresFolder and not qaFolder) or not camera then
		return nil, nil, nil, nil
	end

	local includeList: { Instance } = {}
	if structuresFolder ~= nil then
		table.insert(includeList, structuresFolder)
	end
	if qaFolder ~= nil then
		table.insert(includeList, qaFolder)
	end
	local mouseLoc = UserInputService:GetMouseLocation()
	local unitRay = camera:ViewportPointToRay(mouseLoc.X, mouseLoc.Y)
	cachedHammerRayParams.FilterDescendantsInstances = includeList

	local result = Workspace:Raycast(unitRay.Origin, unitRay.Direction * 120, cachedHammerRayParams)
	if not result or not result.Instance then
		return nil, nil, nil, nil
	end

	local current: Instance? = result.Instance
	while current ~= nil do
		if structuresFolder ~= nil and current.Parent == structuresFolder then
			break
		end
		if qaFolder ~= nil and current:IsA("Model") and current:GetAttribute("IsQaRepairTarget") == true then
			break
		end
		current = current.Parent
	end
	if not current or not current:IsA("Model") then
		return nil, nil, nil, nil
	end

	local uidAttr = current:GetAttribute("BuildUid")
	local pieceTypeAttr = current:GetAttribute("PieceType")
	local tierAttr = current:GetAttribute("Tier")
	if typeof(uidAttr) ~= "string" or typeof(pieceTypeAttr) ~= "string" or typeof(tierAttr) ~= "string" then
		return nil, nil, nil, nil
	end
	return current, uidAttr, BuildingGeometry.CanonicalPieceType(pieceTypeAttr), tierAttr :: BuildTier
end

local function getRemainingRaidBlockSeconds(hoveredModel: Model): number
	local serverTimeAttr = hoveredModel:GetAttribute("LastDamagedServerTime")
	if typeof(serverTimeAttr) == "number" and serverTimeAttr > 0 then
		return BuildingConfig.UpgradeRaidBlockSeconds - (Workspace:GetServerTimeNow() - serverTimeAttr)
	end
	local clockAttr = hoveredModel:GetAttribute("LastDamagedAt")
	if typeof(clockAttr) == "number" and clockAttr > 0 then
		return BuildingConfig.UpgradeRaidBlockSeconds - (os.clock() - clockAttr)
	end
	return 0
end

local function isTargetInRaidOutpostZone(pieceType: BuildPieceType, targetCF: CFrame): boolean
	local zoneParts: { BasePart } = {}
	local seen: { [BasePart]: boolean } = {}
	local function addZoneInst(inst: Instance?)
		if inst == nil then
			return
		end
		if inst:IsA("BasePart") then
			if not seen[inst] then
				seen[inst] = true
				table.insert(zoneParts, inst)
			end
		else
			for _, desc in inst:GetDescendants() do
				if desc:IsA("BasePart") and not seen[desc] then
					seen[desc] = true
					table.insert(zoneParts, desc)
				end
			end
		end
	end
	addZoneInst(Workspace:FindFirstChild("RaidOutpostZone"))
	for _, tagged in CollectionService:GetTagged("RaidOutpostZone") do
		addZoneInst(tagged)
	end
	if #zoneParts == 0 then
		return false
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = zoneParts :: any
	for _, box in BuildingGeometry.GetOverlapBoxes(pieceType, targetCF, 0.25) do
		local hits = Workspace:GetPartBoundsInBox(box.CFrame, box.Size, params)
		if #hits > 0 then
			return true
		end
	end
	return false
end

BuildQueries.isInRaidMode = isInRaidMode
BuildQueries.getActiveStructuresFolder = getActiveStructuresFolder
BuildQueries.refreshPreviewRaycastFilter = refreshPreviewRaycastFilter
BuildQueries.isAnyModalUiOpen = isAnyModalUiOpen
BuildQueries.getLocalBaseTier = getLocalBaseTier
BuildQueries.computeLocalDefenseCapacity = computeLocalDefenseCapacity
BuildQueries.getSelectedMapKey = getSelectedMapKey
BuildQueries.getSelectedPieceType = getSelectedPieceType
BuildQueries.isRepairHammerActive = isRepairHammerActive
BuildQueries.isHammerModeActive = isHammerModeActive
BuildQueries.isDemolishSubModeActive = isDemolishSubModeActive
BuildQueries.formatCostText = formatCostText
BuildQueries.canAffordCost = canAffordCost
BuildQueries.canAffordPiece = canAffordPiece
BuildQueries.ensureGhostModel = ensureGhostModel
BuildQueries.clearTargetHighlight = clearTargetHighlight
BuildQueries.collectPlayerStructureModels = collectPlayerStructureModels
BuildQueries.isSocketOccupiedLocally = isSocketOccupiedLocally
BuildQueries.hasSupportingWallLocally = hasSupportingWallLocally
BuildQueries.getLowestFoundationYLocally = getLowestFoundationYLocally
BuildQueries.buildLocalWallCandidates = buildLocalWallCandidates
BuildQueries.raycastStructureUnderCursor = raycastStructureUnderCursor
BuildQueries.getRemainingRaidBlockSeconds = getRemainingRaidBlockSeconds
BuildQueries.isTargetInRaidOutpostZone = isTargetInRaidOutpostZone

return BuildQueries
