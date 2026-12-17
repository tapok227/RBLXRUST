--!strict
-- Подмодуль BuildingGeometry (публичный API — через Shared.BuildingGeometry).
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Common = require(script.Parent.Common)

type BuildPieceType = Types.BuildPieceType
type BuildOverlapBox = Types.BuildOverlapBox
type DefenseMountSurface = Types.DefenseMountSurface
type ParallelWallCandidate = Common.ParallelWallCandidate
type OverlapCheckResult = Common.OverlapCheckResult

local GRID_SIZE = Common.GRID_SIZE
local WALL_HEIGHT = Common.WALL_HEIGHT
local WALL_BODY_HEIGHT = Common.WALL_BODY_HEIGHT
local HALF_WALL_BODY_HEIGHT = Common.HALF_WALL_BODY_HEIGHT
local QUARTER_WALL_HEIGHT = Common.QUARTER_WALL_HEIGHT
local WALL_THICKNESS = Common.WALL_THICKNESS
local FLOOR_THICKNESS = Common.FLOOR_THICKNESS
local FOUNDATION_THICKNESS = Common.FOUNDATION_THICKNESS
local COS_15_DEG = Common.COS_15_DEG

local Overlap = {}

local NO_BUILD_FOLDERS = {
	"NoBuildZones",
	"Monuments",
	"POI",
	"ExtractionZones",
	"AirdropZones",
	"ResourceNodes",
	"Workbenches",
	"RaidTerminal",
	"RaidOutpostZone",
	"VendorHubZone",
	"QA_VendorHubZone",
}

function Overlap.GetOverlapBoxes(
	pieceType: BuildPieceType,
	worldCF: CFrame,
	expandXZ: number?,
	mountSurface: DefenseMountSurface?
): { BuildOverlapBox }
	local canonical = Common.CanonicalPieceType(pieceType)
	local shrink = BuildingConfig.OverlapShrinkFactor
	local extra = expandXZ or 0
	local hasExpand = expandXZ ~= nil and expandXZ > 0
	local boxes: { BuildOverlapBox } = {}

	if canonical == "foundation" or canonical == "roof" then
		local t = if canonical == "foundation" then FOUNDATION_THICKNESS else FLOOR_THICKNESS
		local baseXZ = if hasExpand then GRID_SIZE else GRID_SIZE * shrink
		table.insert(boxes, {
			CFrame = worldCF * CFrame.new(0, t * 0.5, 0),
			Size = Vector3.new(baseXZ + extra * 2, t * shrink, baseXZ + extra * 2),
		})
	elseif canonical == "triangle_foundation" or canonical == "triangle_floor" then
		local t = if canonical == "triangle_foundation" then FOUNDATION_THICKNESS else FLOOR_THICKNESS
		local w1 = if hasExpand then 7.2 else 6.2
		local d1 = if hasExpand then 3.2 else 2.6
		local w2 = if hasExpand then 3.4 else 2.4
		local d2 = if hasExpand then 3.8 else 3.3
		table.insert(boxes, {
			CFrame = worldCF * CFrame.new(0, t * 0.5, -1.4),
			Size = Vector3.new(w1 + extra * 2, t * shrink, d1 + extra * 2),
		})
		table.insert(boxes, {
			CFrame = worldCF * CFrame.new(0, t * 0.5, 1.55),
			Size = Vector3.new(w2 + extra * 2, t * shrink, d2 + extra * 2),
		})
	elseif canonical == "wall" or canonical == "doorway" or canonical == "window_wall" then
		table.insert(boxes, {
			CFrame = worldCF * CFrame.new(0, WALL_BODY_HEIGHT * 0.5, 0),
			Size = Vector3.new(GRID_SIZE * shrink, WALL_BODY_HEIGHT * shrink, WALL_THICKNESS * shrink),
		})
	elseif canonical == "half_wall" then
		table.insert(boxes, {
			CFrame = worldCF * CFrame.new(0, HALF_WALL_BODY_HEIGHT * 0.5, 0),
			Size = Vector3.new(GRID_SIZE * shrink, HALF_WALL_BODY_HEIGHT * shrink, WALL_THICKNESS * shrink),
		})
	elseif canonical == "quarter_wall" then
		table.insert(boxes, {
			CFrame = worldCF * CFrame.new(0, QUARTER_WALL_HEIGHT * 0.5, 0),
			Size = Vector3.new(GRID_SIZE * shrink, QUARTER_WALL_HEIGHT * shrink, WALL_THICKNESS * shrink),
		})
	elseif canonical == "sloped_roof" then
		table.insert(boxes, {
			CFrame = worldCF * CFrame.new(0, WALL_HEIGHT * 0.5, 0),
			Size = Vector3.new(GRID_SIZE * shrink, WALL_HEIGHT * shrink, GRID_SIZE * shrink),
			IsWedge = true,
		})
	elseif canonical == "square_stairs" then
		table.insert(boxes, {
			CFrame = worldCF * CFrame.new(0, WALL_BODY_HEIGHT * 0.5, 0),
			Size = Vector3.new(9.2, WALL_BODY_HEIGHT * shrink, 9.2),
		})
	elseif canonical == "triangle_stairs" then
		table.insert(boxes, {
			CFrame = worldCF * CFrame.new(0, WALL_BODY_HEIGHT * 0.5, -1.3),
			Size = Vector3.new(6.2, WALL_BODY_HEIGHT * shrink, 2.4),
		})
		table.insert(boxes, {
			CFrame = worldCF * CFrame.new(0, WALL_BODY_HEIGHT * 0.5, 1.8),
			Size = Vector3.new(2.6, WALL_BODY_HEIGHT * shrink, 3.0),
		})
	elseif canonical == "storage_box" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 1.4, 0), Size = Vector3.new(3.4, 2.2, 2.1) })
	elseif canonical == "tool_cupboard" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 2.75, 0), Size = Vector3.new(2.8, 5.0, 2.0) })
	elseif canonical == "workbench_1" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 1.3, 0), Size = Vector3.new(4.2, 2.2, 2.5) })
	elseif canonical == "workbench_2" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 1.8, 0), Size = Vector3.new(4.6, 3.2, 2.7) })
	elseif canonical == "workbench_3" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 2.0, 0), Size = Vector3.new(5.0, 3.6, 2.9) })
	elseif canonical == "research_table" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 1.5, 0), Size = Vector3.new(4.4, 2.6, 2.6) })
	elseif canonical == "assault_ladder" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 4.8, 0), Size = Vector3.new(2.6, 9.2, 1.2) })
	elseif canonical == "barricade" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 2.0, 0), Size = Vector3.new(7.4, 3.8, 1.8) })
	elseif canonical == "floor_spikes" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 0.75, 0), Size = Vector3.new(4.2, 1.1, 4.2) })
	elseif canonical == "landmine" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 0.4, 0), Size = Vector3.new(1.9, 0.55, 1.9) })
	elseif canonical == "shotgun_trap" then
		if mountSurface == "Ceiling" then
			table.insert(boxes, { CFrame = worldCF * CFrame.new(0, -0.85, -0.5), Size = Vector3.new(1.5, 1.3, 2.5) })
		else
			table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 0.05, -1.55), Size = Vector3.new(1.5, 1.3, 2.7) })
		end
	elseif canonical == "auto_turret" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 1.75, 0), Size = Vector3.new(2.2, 3.1, 2.2) })
	elseif canonical == "hbhf_sensor" then
		if mountSurface == "Ceiling" then
			table.insert(boxes, { CFrame = worldCF * CFrame.new(0, -0.5, 0), Size = Vector3.new(1.2, 0.9, 1.2) })
		else
			table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 0, -0.5), Size = Vector3.new(1.2, 1.2, 0.9) })
		end
	elseif canonical == "smart_door" then
		table.insert(boxes, { CFrame = worldCF * CFrame.new(0, 3.75, 0), Size = Vector3.new(4.4, 7.0, 0.55) })
	end
	return boxes
end

local function pointToSegmentDistXZ(point: Vector3, segCenter: Vector3, segRightUnit: Vector3, halfLen: number): number
	local dx = point.X - segCenter.X
	local dz = point.Z - segCenter.Z
	local proj = math.clamp(dx * segRightUnit.X + dz * segRightUnit.Z, -halfLen, halfLen)
	local rx = point.X - (segCenter.X + segRightUnit.X * proj)
	local rz = point.Z - (segCenter.Z + segRightUnit.Z * proj)
	return math.sqrt(rx * rx + rz * rz)
end

function Overlap.CheckParallelWallStacking(
	targetType: BuildPieceType,
	targetCF: CFrame,
	existingPieces: { ParallelWallCandidate }
): (boolean, string?)
	local targetCfg = BuildingConfig.Pieces[targetType]
	if targetCfg == nil or targetCfg.Category ~= "Wall" then
		return true, nil
	end

	local targetPos = targetCF.Position
	local targetRight = Vector3.new(targetCF.RightVector.X, 0, targetCF.RightVector.Z)
	local targetLook = Vector3.new(targetCF.LookVector.X, 0, targetCF.LookVector.Z)
	if targetRight.Magnitude < 0.01 or targetLook.Magnitude < 0.01 then
		return true, nil
	end
	targetRight = targetRight.Unit
	targetLook = targetLook.Unit

	local minParallelDist = BuildingConfig.MinParallelWallDistance
	local searchRadius = BuildingConfig.ParallelWallSearchRadius
	local halfWall = GRID_SIZE * 0.5

	local targetH = Common.GetWallBodyHeight(targetType)
	for _, candidate in existingPieces do
		local cfg = BuildingConfig.Pieces[candidate.PieceType]
		if cfg ~= nil and cfg.Category == "Wall" then
			local otherPos = candidate.CFrame.Position
			local otherH = Common.GetWallBodyHeight(candidate.PieceType)
			local targetMinY = targetPos.Y
			local targetMaxY = targetPos.Y + targetH
			local otherMinY = otherPos.Y
			local otherMaxY = otherPos.Y + otherH
			local verticalOverlap = (targetMinY < otherMaxY - 0.15) and (otherMinY < targetMaxY - 0.15)
			if verticalOverlap then
				local otherRight = Vector3.new(candidate.CFrame.RightVector.X, 0, candidate.CFrame.RightVector.Z)
				local otherLook = Vector3.new(candidate.CFrame.LookVector.X, 0, candidate.CFrame.LookVector.Z)
				if otherRight.Magnitude >= 0.01 and otherLook.Magnitude >= 0.01 then
					otherRight = otherRight.Unit
					otherLook = otherLook.Unit

					local minMidSeg = math.min(
						pointToSegmentDistXZ(targetPos, otherPos, otherRight, halfWall),
						pointToSegmentDistXZ(otherPos, targetPos, targetRight, halfWall)
					)
					if minMidSeg < minParallelDist then
						return false,
							if minMidSeg < 0.5
								then "Wall already exists on this edge"
								else "Too close to existing wall (anti-stacking)"
					end

					if math.abs(targetLook:Dot(otherLook)) >= COS_15_DEG then
						local flatDelta = Vector3.new(otherPos.X - targetPos.X, 0, otherPos.Z - targetPos.Z)
						local alongDist = math.abs(flatDelta:Dot(targetRight))
						local perpDist = math.abs(flatDelta:Dot(targetLook))
						if
							(flatDelta.Magnitude <= searchRadius or alongDist < (GRID_SIZE - 0.8))
							and perpDist < minParallelDist
						then
							return false, "Too close to parallel wall (anti-stacking)"
						end
					end
				end
			end
		end
	end
	return true, nil
end

function Overlap.IsNoBuildInstance(inst: Instance, allowRaidOutpostZone: boolean?): boolean
	local current: Instance? = inst
	while current ~= nil and current ~= Workspace do
		local isOutpostZone = current.Name == "RaidOutpostZone" or CollectionService:HasTag(current, "RaidOutpostZone")
		if
			CollectionService:HasTag(current, "NoBuild")
			or CollectionService:HasTag(current, "Monument")
			or current:GetAttribute("NoBuild") == true
			or (
				current.Parent == Workspace
				and table.find(NO_BUILD_FOLDERS, current.Name) ~= nil
				and not (allowRaidOutpostZone == true and isOutpostZone)
			)
		then
			return true
		end
		current = current.Parent
	end
	return false
end

local function isStructureOrCharacterPart(inst: Instance): (boolean, boolean)
	local pFolder = Workspace:FindFirstChild("PlayerBaseStructures")
	local rFolder = Workspace:FindFirstChild("RaidTargetStructures")
	local oFolder = Workspace:FindFirstChild("RaidOutpostStructures")
	if
		(pFolder and inst:IsDescendantOf(pFolder))
		or (rFolder and inst:IsDescendantOf(rFolder))
		or (oFolder and inst:IsDescendantOf(oFolder))
	then
		return true, false
	end
	local cur: Instance? = inst
	while cur ~= nil and cur ~= Workspace do
		if cur:IsA("Model") and cur:FindFirstChildOfClass("Humanoid") ~= nil then
			return false, true
		end
		cur = cur.Parent
	end
	return false, false
end

local function isPointInsideBox(point: Vector3, boxCF: CFrame, boxSize: Vector3): boolean
	local localPos = boxCF:PointToObjectSpace(point)
	local half = boxSize * 0.5
	return math.abs(localPos.X) <= half.X and math.abs(localPos.Y) <= half.Y and math.abs(localPos.Z) <= half.Z
end

local function checkNoBuildVolumes(boxes: { BuildOverlapBox }, allowRaidOutpostZone: boolean?): boolean
	for _, folderName in NO_BUILD_FOLDERS do
		if allowRaidOutpostZone == true and folderName == "RaidOutpostZone" then
			continue
		end
		local inst = Workspace:FindFirstChild(folderName)
		if inst ~= nil then
			local parts = if inst:IsA("BasePart") then { inst } else inst:GetDescendants()
			for _, desc in parts do
				if desc:IsA("BasePart") then
					for _, box in boxes do
						if isPointInsideBox(box.CFrame.Position, desc.CFrame, desc.Size + box.Size) then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

local function filterExactWedgeHits(box: BuildOverlapBox, rawParts: { BasePart }): { BasePart }
	local result: { BasePart } = {}
	local wedges: { Instance } = {}
	for _, part in rawParts do
		if part:IsA("WedgePart") then
			table.insert(wedges, part)
		else
			table.insert(result, part)
		end
	end
	if #wedges == 0 then
		return result
	end
	local probe = Instance.new("Part")
	probe.Anchored = true
	probe.CanCollide = false
	probe.CanQuery = false
	probe.CanTouch = false
	probe.Transparency = 1
	probe.Size = box.Size
	probe.CFrame = box.CFrame
	probe.Parent = Workspace
	local wParams = OverlapParams.new()
	wParams.FilterType = Enum.RaycastFilterType.Include
	wParams.FilterDescendantsInstances = wedges
	local ok, hits = pcall(function()
		return Workspace:GetPartsInPart(probe, wParams)
	end)
	probe:Destroy()
	if ok and type(hits) == "table" then
		for _, w in hits do
			table.insert(result, w)
		end
	end
	return result
end

local function queryOverlapBox(box: BuildOverlapBox, params: OverlapParams): { BasePart }
	if box.IsWedge == true then
		local wedgeProbe = Instance.new("WedgePart")
		wedgeProbe.Anchored = true
		wedgeProbe.CanCollide = false
		wedgeProbe.CanQuery = false
		wedgeProbe.CanTouch = false
		wedgeProbe.Transparency = 1
		wedgeProbe.Size = box.Size
		wedgeProbe.CFrame = box.CFrame
		wedgeProbe.Parent = Workspace
		local ok, hits = pcall(function()
			return Workspace:GetPartsInPart(wedgeProbe, params)
		end)
		wedgeProbe:Destroy()
		if ok and type(hits) == "table" then
			return hits :: { BasePart }
		end
		return {}
	end
	return filterExactWedgeHits(box, Workspace:GetPartBoundsInBox(box.CFrame, box.Size, params))
end

function Overlap.CheckWorldOverlap(
	pieceType: BuildPieceType,
	targetCF: CFrame,
	excludeInstances: { Instance }?,
	isDetachedFoundation: boolean,
	allowRaidOutpostZone: boolean?,
	mountSurface: DefenseMountSurface?
): OverlapCheckResult
	local cfg = BuildingConfig.Pieces[pieceType]
	if cfg == nil then
		return { Allowed = false, Reason = "Unknown building piece" }
	end

	local boxes = Overlap.GetOverlapBoxes(pieceType, targetCF, nil, mountSurface)
	if checkNoBuildVolumes(boxes, allowRaidOutpostZone) then
		return { Allowed = false, Reason = "Blocked by restricted zone" }
	end

	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = excludeInstances or {}

	for _, box in boxes do
		local parts = queryOverlapBox(box, params)
		for _, part in parts do
			if Overlap.IsNoBuildInstance(part, allowRaidOutpostZone) then
				return { Allowed = false, Reason = "Blocked by restricted zone" }
			end
			local isStruct, isChar = isStructureOrCharacterPart(part)
			if isStruct then
				return { Allowed = false, Reason = "Overlaps existing structure" }
			elseif isChar then
				return { Allowed = false, Reason = "Blocked by player" }
			elseif
				part.CanCollide
				and not part:IsA("Terrain")
				and part.Name ~= "Baseplate"
				and part.Name ~= "Ground"
			then
				if
					(cfg.Category ~= "Foundation" and not cfg.AssaultDeployable)
					or (part.Position.Y + part.Size.Y * 0.5) > (targetCF.Position.Y + 0.35)
				then
					return { Allowed = false, Reason = "Blocked by obstacle" }
				end
			end
		end
	end

	if isDetachedFoundation and cfg.Category == "Foundation" then
		for _, box in Overlap.GetOverlapBoxes(pieceType, targetCF, BuildingConfig.FreeFoundationSpacing) do
			local tallBox: BuildOverlapBox =
				{ CFrame = box.CFrame * CFrame.new(0, 2.0, 0), Size = Vector3.new(box.Size.X, 8.0, box.Size.Z) }
			for _, part in
				filterExactWedgeHits(tallBox, Workspace:GetPartBoundsInBox(tallBox.CFrame, tallBox.Size, params))
			do
				local isStruct = isStructureOrCharacterPart(part)
				if isStruct then
					return { Allowed = false, Reason = "Too close to existing base (use sockets)" }
				end
			end
		end
	end

	return { Allowed = true, Reason = nil }
end

return Overlap
