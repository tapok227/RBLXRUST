--!strict
-- Рендер-цикл превью постройки: снап к сокетам, проверки, подсветка.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Defenses = require(ReplicatedStorage.Shared.configs.Defenses)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local State = require(script.Parent.BuildState)
local BuildHammer = require(script.Parent.BuildHammer)
local BuildQueries = require(script.Parent.BuildQueries)
local BuildUI = require(script.Parent.BuildUI)

type BuildPieceType = Types.BuildPieceType
type DefenseMountSurface = Types.DefenseMountSurface
type BuildingControllerApi = State.BuildingControllerApi

local COLOR_GHOST_VALID_GRID = State.COLOR_GHOST_VALID_GRID
local COLOR_GHOST_VALID_SOCKET = State.COLOR_GHOST_VALID_SOCKET
local COLOR_GHOST_INVALID = State.COLOR_GHOST_INVALID
local PLACE_RAY_DISTANCE = State.PLACE_RAY_DISTANCE
local SOCKET_SEARCH_RADIUS_FOUNDATION = State.SOCKET_SEARCH_RADIUS_FOUNDATION
local SOCKET_SEARCH_RADIUS_OTHER = State.SOCKET_SEARCH_RADIUS_OTHER
local cachedPreviewRayParams = State.cachedPreviewRayParams
local updateHammerHover = BuildHammer.updateHammerHover
local isInRaidMode = BuildQueries.isInRaidMode
local getActiveStructuresFolder = BuildQueries.getActiveStructuresFolder
local isAnyModalUiOpen = BuildQueries.isAnyModalUiOpen
local getLocalBaseTier = BuildQueries.getLocalBaseTier
local computeLocalDefenseCapacity = BuildQueries.computeLocalDefenseCapacity
local getSelectedPieceType = BuildQueries.getSelectedPieceType
local isHammerModeActive = BuildQueries.isHammerModeActive
local canAffordCost = BuildQueries.canAffordCost
local canAffordPiece = BuildQueries.canAffordPiece
local ensureGhostModel = BuildQueries.ensureGhostModel
local clearTargetHighlight = BuildQueries.clearTargetHighlight
local collectPlayerStructureModels = BuildQueries.collectPlayerStructureModels
local isSocketOccupiedLocally = BuildQueries.isSocketOccupiedLocally
local hasSupportingWallLocally = BuildQueries.hasSupportingWallLocally
local getLowestFoundationYLocally = BuildQueries.getLowestFoundationYLocally
local buildLocalWallCandidates = BuildQueries.buildLocalWallCandidates
local isTargetInRaidOutpostZone = BuildQueries.isTargetInRaidOutpostZone
local updateBuildUiVisuals = BuildUI.updateBuildUiVisuals

local BuildPreview = {}

-- API BuildingController приходит через Bind (прямой require дал бы цикл).
local BuildingController: BuildingControllerApi = nil :: any

function BuildPreview.Bind(controller: BuildingControllerApi)
	BuildingController = controller
end

local function updatePreviewAndHighlight()
	if not BuildingController.IsBuildMode() or isAnyModalUiOpen() then
		State.previewCFrame = nil
		State.previewParentUid = nil
		State.previewSocketId = nil
		State.previewPlaceable = false
		if State.ghostModel then
			State.ghostModel.Parent = nil
		end
		clearTargetHighlight()
		return
	end

	if isHammerModeActive() then
		updateHammerHover()
		return
	end

	clearTargetHighlight()

	local localPlayer = Players.LocalPlayer
	local camera = Workspace.CurrentCamera
	local character = if localPlayer then localPlayer.Character else nil
	local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not localPlayer or not camera or not hrp or not hrp:IsA("BasePart") then
		State.previewCFrame = nil
		State.previewPlaceable = false
		if State.ghostModel then
			State.ghostModel.Parent = nil
		end
		return
	end

	local selectedType = getSelectedPieceType()
	local pieceCfg = BuildingConfig.Pieces[selectedType]
	if pieceCfg == nil then
		return
	end

	local mouseLoc = UserInputService:GetMouseLocation()
	local unitRay = camera:ViewportPointToRay(mouseLoc.X, mouseLoc.Y)

	local result = Workspace:Raycast(unitRay.Origin, unitRay.Direction * PLACE_RAY_DISTANCE, cachedPreviewRayParams)
	local aimPos = if result
		then result.Position
		else (unitRay.Origin + unitRay.Direction * BuildingConfig.MaxBuildDistance)

	local inRaid = isInRaidMode()
	local hitStructureModel: Model? = nil
	local structuresFolder = getActiveStructuresFolder()
	if result and structuresFolder and result.Instance:IsDescendantOf(structuresFolder) then
		local cur: Instance? = result.Instance
		while cur ~= nil and cur.Parent ~= structuresFolder do
			cur = cur.Parent
		end
		if cur and cur:IsA("Model") then
			hitStructureModel = cur
		end
	end

	local playerModels = collectPlayerStructureModels()
	local defCfg = Defenses.Get(selectedType)
	if pieceCfg.IsDefense == true and defCfg ~= nil then
		local targetCF = CFrame.new(aimPos) * CFrame.Angles(0, math.rad(State.currentYawDeg), 0)
		local mountSurface: DefenseMountSurface = if defCfg.AllowedMount == "WallOrCeiling" then "Wall" else "Floor"
		local hasValidTarget = true
		local reason = ""
		local overlapExcludes = table.clone(State.cachedPreviewExcludes)

		if inRaid then
			hasValidTarget = false
			reason = "Ловушки и турели запрещены в рейде"
		else
			local usedCap, maxCap = computeLocalDefenseCapacity()
			if (usedCap + defCfg.CapacityCost) > maxCap then
				hasValidTarget = false
				reason = string.format("Лимит защиты: %d/%d (+%d)", usedCap, maxCap, defCfg.CapacityCost)
			end
		end

		if defCfg.AllowedMount == "Floor" then
			mountSurface = "Floor"
			local groundResult = result
			if groundResult == nil then
				local downOrigin = Vector3.new(aimPos.X, aimPos.Y + 2.5, aimPos.Z)
				groundResult = Workspace:Raycast(downOrigin, Vector3.new(0, -5.5, 0), cachedPreviewRayParams)
			end
			if
				groundResult ~= nil
				and groundResult.Normal.Y >= 0.7
				and not BuildingGeometry.IsNoBuildInstance(groundResult.Instance, false)
			then
				targetCF = CFrame.new(groundResult.Position) * CFrame.Angles(0, math.rad(State.currentYawDeg), 0)
			else
				hasValidTarget = false
				if #reason == 0 then
					reason = "Требуется ровный пол или фундамент"
				end
			end
		elseif defCfg.AllowedMount == "Doorway" then
			mountSurface = "Floor"
			local bestDoorway: Model? = nil
			local bestDist = 7.5
			for _, pModel in playerModels do
				local pTypeAttr = pModel:GetAttribute("PieceType")
				if typeof(pTypeAttr) == "string" and BuildingGeometry.CanonicalPieceType(pTypeAttr) == "doorway" then
					local d = (pModel:GetPivot().Position - aimPos).Magnitude
					if d < bestDist then
						bestDist = d
						bestDoorway = pModel
					end
				end
			end
			if bestDoorway ~= nil then
				targetCF = bestDoorway:GetPivot()
				table.insert(overlapExcludes, bestDoorway)
			else
				local groundResult = result
				if groundResult == nil then
					local downOrigin = Vector3.new(aimPos.X, aimPos.Y + 2.5, aimPos.Z)
					groundResult = Workspace:Raycast(downOrigin, Vector3.new(0, -5.5, 0), cachedPreviewRayParams)
				end
				if
					groundResult ~= nil
					and groundResult.Normal.Y >= 0.7
					and not BuildingGeometry.IsNoBuildInstance(groundResult.Instance, false)
				then
					targetCF = CFrame.new(groundResult.Position) * CFrame.Angles(0, math.rad(State.currentYawDeg), 0)
				else
					hasValidTarget = false
					if #reason == 0 then
						reason = "Наведите на дверной проём (Doorway) или ровный пол"
					end
				end
			end
		else
			if
				result ~= nil
				and hitStructureModel ~= nil
				and hitStructureModel:GetAttribute("OwnerUserId") == localPlayer.UserId
			then
				local hostTypeAttr = hitStructureModel:GetAttribute("PieceType")
				local hostType = if typeof(hostTypeAttr) == "string"
					then BuildingGeometry.CanonicalPieceType(hostTypeAttr)
					else nil
				local hostCfg = if hostType ~= nil then BuildingConfig.Pieces[hostType] else nil
				if
					result.Normal.Y <= -0.7
					and hostCfg ~= nil
					and (hostCfg.Category == "Floor" or hostCfg.Category == "Foundation")
				then
					mountSurface = "Ceiling"
					targetCF = CFrame.new(result.Position) * CFrame.Angles(0, math.rad(State.currentYawDeg), 0)
					table.insert(overlapExcludes, hitStructureModel)
				elseif math.abs(result.Normal.Y) <= 0.35 and hostCfg ~= nil and hostCfg.Category == "Wall" then
					local horizNormal = Vector3.new(result.Normal.X, 0, result.Normal.Z)
					if horizNormal.Magnitude >= 0.05 then
						mountSurface = "Wall"
						targetCF = CFrame.lookAt(result.Position, result.Position + horizNormal.Unit)
						table.insert(overlapExcludes, hitStructureModel)
					else
						hasValidTarget = false
						if #reason == 0 then
							reason = "Наведите на свою стену или потолок"
						end
					end
				else
					hasValidTarget = false
					if #reason == 0 then
						reason =
							"Ловушка-дробовик крепится на стену или потолок"
					end
				end
			else
				hasValidTarget = false
				if #reason == 0 then
					reason = "Наведите на свою стену или потолок"
				end
			end
		end

		if hasValidTarget then
			if (hrp.Position - targetCF.Position).Magnitude > BuildingConfig.MaxBuildDistance then
				hasValidTarget = false
				reason = string.format("Too far (>%d studs)", BuildingConfig.MaxBuildDistance)
			elseif #State.savedPieces >= BuildingConfig.MaxPiecesPerBase then
				hasValidTarget = false
				reason = "Max pieces limit reached"
			elseif isTargetInRaidOutpostZone(selectedType, targetCF) then
				hasValidTarget = false
				reason = "Запрещено в RaidOutpostZone"
			elseif not canAffordPiece(selectedType, pieceCfg) then
				hasValidTarget = false
				reason = "Недостаточно ресурсов/предметов"
			else
				local canonicalSelected = BuildingGeometry.CanonicalPieceType(selectedType)
				for _, existing in playerModels do
					local exTypeAttr = existing:GetAttribute("PieceType")
					if typeof(exTypeAttr) == "string" then
						local exType = BuildingGeometry.CanonicalPieceType(exTypeAttr)
						local exCfg = BuildingConfig.Pieces[exType]
						if exCfg ~= nil and exCfg.IsDefense == true then
							local dist = (existing:GetPivot().Position - targetCF.Position).Magnitude
							local isLogicPiece = canonicalSelected == "hbhf_sensor"
								or canonicalSelected == "smart_door"
								or exType == "hbhf_sensor"
								or exType == "smart_door"
							if isLogicPiece then
								if canonicalSelected == exType and dist < 1.2 then
									hasValidTarget = false
									reason = "Слишком близко к такому же модулю"
									break
								end
							elseif canonicalSelected == "auto_turret" and exType == "auto_turret" then
								if dist < Config.MIN_TURRET_DISTANCE then
									hasValidTarget = false
									reason =
										"Слишком близко к другой турели (интерференция)"
									break
								end
							elseif
								(canonicalSelected == "auto_turret" and exType == "shotgun_trap")
								or (canonicalSelected == "shotgun_trap" and exType == "auto_turret")
							then
								if dist < Config.MIN_TRAP_DISTANCE then
									hasValidTarget = false
									reason =
										"Слишком близко к другой турели (интерференция)"
									break
								end
							elseif canonicalSelected == "shotgun_trap" and exType == "shotgun_trap" then
								if dist < Config.MIN_TRAP_DISTANCE then
									hasValidTarget = false
									reason =
										"Слишком близко к другой ловушке-дробовику"
									break
								end
							elseif dist < 2.0 then
								hasValidTarget = false
								reason =
									"Слишком близко к другой ловушке или турели"
								break
							end
						end
					end
				end
				if hasValidTarget then
					local overlap = BuildingGeometry.CheckWorldOverlap(
						selectedType,
						targetCF,
						overlapExcludes,
						false,
						false,
						mountSurface
					)
					if not overlap.Allowed then
						hasValidTarget = false
						reason = overlap.Reason or "Blocked"
					end
				end
			end
		end

		local ghost = ensureGhostModel(selectedType, mountSurface)
		State.previewCFrame = targetCF
		State.previewParentUid = nil
		State.previewSocketId = nil
		State.previewRotStep = State.currentRotStep
		State.previewMountSurface = mountSurface
		State.previewPlaceable = hasValidTarget
		State.previewStatusMessage = reason

		ghost:PivotTo(targetCF)
		BuildingGeometry.SetGhostColor(ghost, if hasValidTarget then COLOR_GHOST_VALID_GRID else COLOR_GHOST_INVALID)
		ghost.Parent = Workspace
		updateBuildUiVisuals()
		return
	end

	State.previewMountSurface = nil
	local ghost = ensureGhostModel(selectedType, nil)
	local isFoundation = (pieceCfg.Category == "Foundation")
	local isAssaultDeployable = (pieceCfg.AssaultDeployable == true)
	local bestScore = if isFoundation then SOCKET_SEARCH_RADIUS_FOUNDATION else SOCKET_SEARCH_RADIUS_OTHER

	local bestCF: CFrame? = nil
	local bestParentUid: string? = nil
	local bestSocketId: string? = nil
	local bestSocketKind: Types.BuildSocketKind? = nil
	local bestParentType: BuildPieceType? = nil
	local bestParentCF: CFrame? = nil
	local bestRotStep = State.currentRotStep

	for _, parentModel in playerModels do
		local uidAttr = parentModel:GetAttribute("BuildUid")
		local typeAttr = parentModel:GetAttribute("PieceType")
		if typeof(uidAttr) == "string" and typeof(typeAttr) == "string" then
			local parentType = BuildingGeometry.CanonicalPieceType(typeAttr)
			local parentCF = parentModel:GetPivot()
			local hitBonus = if parentModel == hitStructureModel then 2.0 else 0

			for _, socket in BuildingGeometry.GetPieceSockets(parentType) do
				if BuildingGeometry.IsSocketCompatible(parentType, socket, selectedType) then
					local stepsToTry: { number } = { State.currentRotStep }
					if socket.Kind == "WallTop" and pieceCfg.Category == "Floor" then
						if selectedType == "sloped_roof" then
							local basePitch = (State.currentRotStep % 4) * 2
							stepsToTry = { basePitch, basePitch + 1 }
						else
							stepsToTry = { 0, 1 }
						end
					end
					for _, candStep in stepsToTry do
						if
							not isSocketOccupiedLocally(
								parentModel,
								parentType,
								parentCF,
								socket,
								selectedType,
								playerModels,
								candStep
							)
						then
							local candidateCF = BuildingGeometry.ComputeSnappedCFrame(
								parentType,
								parentCF,
								socket,
								selectedType,
								candStep
							)
							local sockPos = (parentCF * socket.LocalCFrame).Position
							local distToAim = if pieceCfg.Category == "Foundation"
									or pieceCfg.Category == "Floor"
								then (aimPos - candidateCF.Position).Magnitude * 0.65 + (aimPos - sockPos).Magnitude * 0.35
								else (aimPos - sockPos).Magnitude
							local score = distToAim - hitBonus
							if score < bestScore then
								bestScore = score
								bestCF = candidateCF
								bestParentUid = uidAttr
								bestSocketId = socket.Id
								bestSocketKind = socket.Kind
								bestParentType = parentType
								bestParentCF = parentCF
								bestRotStep = candStep
							end
						end
					end
				end
			end
		end
	end

	local targetCF: CFrame
	local parentUid: string? = nil
	local socketId: string? = nil
	local chosenRotStep = State.currentRotStep
	local hasValidTarget = true
	local reason = ""

	if bestCF ~= nil and bestParentUid ~= nil and bestSocketId ~= nil then
		targetCF = bestCF
		parentUid = bestParentUid
		socketId = bestSocketId
		chosenRotStep = bestRotStep

		if bestSocketKind == "Top" and bestParentType ~= nil and bestParentCF ~= nil then
			if not hasSupportingWallLocally(bestParentType, bestParentCF, playerModels) then
				hasValidTarget = false
				reason = "Requires supporting wall"
			end
		end

		local groundRefY = getLowestFoundationYLocally(playerModels, targetCF.Position.Y)
		local maxAllowedY = groundRefY + BuildingConfig.MaxBuildHeight * BuildingConfig.WallHeight + 2.0
		if hasValidTarget and targetCF.Position.Y > maxAllowedY then
			hasValidTarget = false
			reason = "Max build height reached"
		end
	elseif isFoundation or isAssaultDeployable then
		local groundResult = result
		if groundResult == nil or hitStructureModel ~= nil then
			local downOrigin = Vector3.new(aimPos.X, aimPos.Y + 4.0, aimPos.Z)
			groundResult = Workspace:Raycast(downOrigin, Vector3.new(0, -12.0, 0), cachedPreviewRayParams)
		end

		if
			groundResult ~= nil
			and groundResult.Normal.Y >= 0.65
			and not BuildingGeometry.IsNoBuildInstance(groundResult.Instance, inRaid)
		then
			if isAssaultDeployable then
				targetCF = CFrame.new(groundResult.Position) * CFrame.Angles(0, math.rad(State.currentYawDeg), 0)
			else
				local gridStep = BuildingConfig.GridSize
				local snapX = math.round(groundResult.Position.X / gridStep) * gridStep
				local snapZ = math.round(groundResult.Position.Z / gridStep) * gridStep
				targetCF = CFrame.new(snapX, groundResult.Position.Y, snapZ)
					* CFrame.Angles(0, math.rad(State.currentYawDeg), 0)
			end
		else
			targetCF = CFrame.new(aimPos.X, aimPos.Y, aimPos.Z) * CFrame.Angles(0, math.rad(State.currentYawDeg), 0)
			hasValidTarget = false
			reason = "Aim at flat ground or socket"
		end
	else
		targetCF = CFrame.new(aimPos) * CFrame.Angles(0, math.rad(State.currentYawDeg), 0)
		hasValidTarget = false
		reason = "Snap to valid socket"
	end

	if hasValidTarget then
		if inRaid and selectedType == "tool_cupboard" then
			hasValidTarget = false
			reason = "Tool Cupboard disabled in raid"
		elseif inRaid and not isAssaultDeployable and not isTargetInRaidOutpostZone(selectedType, targetCF) then
			hasValidTarget = false
			reason = "Outpost zone only (use ladder/barricade outside)"
		elseif (hrp.Position - targetCF.Position).Magnitude > BuildingConfig.MaxBuildDistance then
			hasValidTarget = false
			reason = string.format("Too far (>%d studs)", BuildingConfig.MaxBuildDistance)
		elseif not inRaid and #State.savedPieces >= BuildingConfig.MaxPiecesPerBase then
			hasValidTarget = false
			reason = "Max pieces limit reached"
		elseif not inRaid and pieceCfg.RequiredBaseTier ~= nil and getLocalBaseTier() < pieceCfg.RequiredBaseTier then
			hasValidTarget = false
			reason = string.format("Requires Base Tier %d", pieceCfg.RequiredBaseTier)
		elseif not canAffordCost(pieceCfg.Cost) then
			hasValidTarget = false
			reason = "Not enough resources"
		else
			if not inRaid and pieceCfg.MaxPerBase ~= nil then
				local existingCount = 0
				for _, p in State.savedPieces do
					if BuildingGeometry.CanonicalPieceType(p.PieceType) == selectedType then
						existingCount += 1
					end
				end
				if existingCount >= pieceCfg.MaxPerBase then
					hasValidTarget = false
					reason = string.format("Max %d %s per base", pieceCfg.MaxPerBase, pieceCfg.Name)
				end
			end
		end
		if hasValidTarget then
			local wallOk, wallReason = BuildingGeometry.CheckParallelWallStacking(
				selectedType,
				targetCF,
				buildLocalWallCandidates(playerModels)
			)
			if not wallOk then
				hasValidTarget = false
				reason = wallReason or "Anti-stacking: too close to wall"
			else
				local overlap = BuildingGeometry.CheckWorldOverlap(
					selectedType,
					targetCF,
					State.cachedPreviewExcludes,
					parentUid == nil,
					inRaid
				)
				if not overlap.Allowed then
					hasValidTarget = false
					reason = overlap.Reason or "Blocked"
				end
			end
		end
	end

	State.previewCFrame = targetCF
	State.previewParentUid = parentUid
	State.previewSocketId = socketId
	State.previewRotStep = chosenRotStep
	State.previewPlaceable = hasValidTarget
	State.previewStatusMessage = reason

	ghost:PivotTo(targetCF)
	local ghostColor = if not hasValidTarget
		then COLOR_GHOST_INVALID
		elseif socketId ~= nil then COLOR_GHOST_VALID_SOCKET
		else COLOR_GHOST_VALID_GRID
	BuildingGeometry.SetGhostColor(ghost, ghostColor)
	ghost.Parent = Workspace
	updateBuildUiVisuals()
end

BuildPreview.updatePreviewAndHighlight = updatePreviewAndHighlight

return BuildPreview
