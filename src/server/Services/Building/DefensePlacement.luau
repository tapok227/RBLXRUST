--!strict
-- Размещение обороны: ёмкость, поверхность крепления, проверка постановки.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Defenses = require(ReplicatedStorage.Shared.configs.Defenses)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local ValidatorShared = require(ServerScriptService.Server.Services.Building.ValidatorShared)
local Sockets = require(ServerScriptService.Server.Services.Building.Sockets)
local PlacementChecks = require(ServerScriptService.Server.Services.Building.PlacementChecks)

type BuildPieceType = Types.BuildPieceType
type SavedBuildPiece = Types.SavedBuildPiece
type DefenseMountSurface = Types.DefenseMountSurface
type LivePieceEntry = ValidatorShared.LivePieceEntry
type PlacementValidationInput = ValidatorShared.PlacementValidationInput
type PlacementValidationResult = ValidatorShared.PlacementValidationResult

local DEFENSE_MIN_SPACING = ValidatorShared.DEFENSE_MIN_SPACING

local DefensePlacement = {}

function DefensePlacement.ComputeDefenseCapacity(pieces: { SavedBuildPiece }, baseTier: number): (number, number)
	local used = 0
	for _, piece in pieces do
		local canonical = BuildingGeometry.CanonicalPieceType(piece.PieceType)
		local defCfg = Defenses.Get(canonical)
		if defCfg ~= nil then
			used += defCfg.CapacityCost
		end
	end
	local maxCapacity = Defenses.GetCapacityLimit(baseTier)
	return used, maxCapacity
end

local function raycastDefenseSurface(origin: Vector3, direction: Vector3, playerCharacter: Model?): RaycastResult?
	local excludeList: { Instance } = {}
	if playerCharacter ~= nil then
		table.insert(excludeList, playerCharacter)
	end
	for _, folderName in { "LootContainers", "RaidOutpostZone", "ResourceNodes" } do
		local folder = Workspace:FindFirstChild(folderName)
		if folder ~= nil then
			table.insert(excludeList, folder)
		end
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeList

	for _ = 1, 6 do
		local result = Workspace:Raycast(origin, direction, params)
		if result == nil then
			return nil
		end
		if result.Instance.CanCollide == false and not result.Instance:IsA("Terrain") then
			table.insert(excludeList, result.Instance)
			params.FilterDescendantsInstances = excludeList
		else
			return result
		end
	end
	return nil
end

local function findPlayerStructureEntryFromPart(
	hitInstance: Instance,
	playerRecords: { [string]: LivePieceEntry }
): LivePieceEntry?
	local current: Instance? = hitInstance
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") then
			local uidAttr = current:GetAttribute("BuildUid")
			if typeof(uidAttr) == "string" and #uidAttr > 0 then
				return playerRecords[uidAttr]
			end
		end
		current = current.Parent
	end
	return nil
end

local function validateDefensePlacement(
	input: PlacementValidationInput,
	pieceType: BuildPieceType
): PlacementValidationResult
	if input.IsRaidMode == true then
		return {
			Allowed = false,
			Reason = "Ловушки и турели нельзя устанавливать во время рейда",
		}
	end

	local defCfg = Defenses.Get(pieceType)
	if defCfg == nil then
		return { Allowed = false, Reason = "Invalid defense type" }
	end

	local usedCap, maxCap = DefensePlacement.ComputeDefenseCapacity(input.BasePieces, input.PlayerBaseTier or 0)
	if usedCap + defCfg.CapacityCost > maxCap then
		return {
			Allowed = false,
			Reason = string.format(
				"Лимит защиты превышен: %d / %d очков (+%d)",
				usedCap,
				maxCap,
				defCfg.CapacityCost
			),
		}
	end

	if PlacementChecks.IsInRaidOutpostZone(pieceType, input.RequestedCFrame) then
		return {
			Allowed = false,
			Reason = "Установка защиты в зоне рейд-кибитки (RaidOutpostZone) запрещена",
		}
	end

	local authoritativeCF: CFrame
	local resolvedMount: DefenseMountSurface
	local resolvedParentUid: string? = nil
	local excludeOverlap: { Instance }? = nil

	if defCfg.AllowedMount == "Floor" then
		local hit = raycastDefenseSurface(
			input.RequestedCFrame.Position + Vector3.new(0, 2.5, 0),
			Vector3.new(0, -5.5, 0),
			input.Character
		)
		if hit == nil or hit.Normal.Y < 0.7 then
			return {
				Allowed = false,
				Reason = "Требуется ровная поверхность пола или фундамента",
			}
		end
		if BuildingGeometry.IsNoBuildInstance(hit.Instance, false) then
			return {
				Allowed = false,
				Reason = "Установка в запрещённой зоне невозможна",
			}
		end
		local yawDeg = BuildingGeometry.QuantizeYaw30(BuildingGeometry.ExtractYawDegrees(input.RequestedCFrame))
		authoritativeCF = CFrame.new(hit.Position) * CFrame.Angles(0, math.rad(yawDeg), 0)
		resolvedMount = "Floor"
		local hostEntry = findPlayerStructureEntryFromPart(hit.Instance, input.PlayerRecords)
		if hostEntry ~= nil then
			local hostCanonical = BuildingGeometry.CanonicalPieceType(hostEntry.Piece.PieceType)
			if hostCanonical == "quarter_wall" or hostCanonical == "sloped_roof" then
				return {
					Allowed = false,
					Reason = "Нельзя устанавливать защиту на четверть стены или скатную крышу",
				}
			end
			resolvedParentUid = hostEntry.Piece.Uid
		end
	elseif defCfg.AllowedMount == "Doorway" then
		local bestDoorway: LivePieceEntry? = nil
		local bestDist = 7.5
		for _, entry in input.PlayerRecords do
			if
				entry.Model.Parent ~= nil
				and BuildingGeometry.CanonicalPieceType(entry.Piece.PieceType) == "doorway"
			then
				local d = (entry.CFrame.Position - input.RequestedCFrame.Position).Magnitude
				if d < bestDist then
					bestDist = d
					bestDoorway = entry
				end
			end
		end
		if bestDoorway ~= nil then
			authoritativeCF = bestDoorway.CFrame
			resolvedMount = "Floor"
			resolvedParentUid = bestDoorway.Piece.Uid
			excludeOverlap = { bestDoorway.Model }
		else
			local hit = raycastDefenseSurface(
				input.RequestedCFrame.Position + Vector3.new(0, 2.5, 0),
				Vector3.new(0, -5.5, 0),
				input.Character
			)
			if hit == nil or hit.Normal.Y < 0.7 then
				return {
					Allowed = false,
					Reason = "Наведите на дверной проём (Doorway) или ровный пол",
				}
			end
			if BuildingGeometry.IsNoBuildInstance(hit.Instance, false) then
				return {
					Allowed = false,
					Reason = "Установка в запрещённой зоне невозможна",
				}
			end
			local yawDeg = BuildingGeometry.QuantizeYaw30(BuildingGeometry.ExtractYawDegrees(input.RequestedCFrame))
			authoritativeCF = CFrame.new(hit.Position) * CFrame.Angles(0, math.rad(yawDeg), 0)
			resolvedMount = "Floor"
			local hostEntry = findPlayerStructureEntryFromPart(hit.Instance, input.PlayerRecords)
			if hostEntry ~= nil then
				local hostCanonical = BuildingGeometry.CanonicalPieceType(hostEntry.Piece.PieceType)
				if hostCanonical == "quarter_wall" or hostCanonical == "sloped_roof" then
					return {
						Allowed = false,
						Reason = "Нельзя устанавливать защиту на четверть стены или скатную крышу",
					}
				end
				resolvedParentUid = hostEntry.Piece.Uid
			end
		end
	else
		local mountHint: DefenseMountSurface = if input.MountSurface == "Ceiling" then "Ceiling" else "Wall"
		if mountHint == "Ceiling" then
			local hit = raycastDefenseSurface(
				input.RequestedCFrame.Position - Vector3.new(0, 1.5, 0),
				Vector3.new(0, 4.0, 0),
				input.Character
			)
			if hit == nil or hit.Normal.Y > -0.7 then
				return {
					Allowed = false,
					Reason = "Ловушка-дробовик крепится на стену или потолок",
				}
			end
			local hostEntry = findPlayerStructureEntryFromPart(hit.Instance, input.PlayerRecords)
			if hostEntry == nil or hostEntry.Model.Parent == nil then
				return {
					Allowed = false,
					Reason = "Крепление возможно только на свои постройки",
				}
			end
			local hostCfg = BuildingConfig.Pieces[hostEntry.Piece.PieceType]
			if hostCfg == nil or (hostCfg.Category ~= "Floor" and hostCfg.Category ~= "Foundation") then
				return {
					Allowed = false,
					Reason = "Для потолочного крепления требуется перекрытие",
				}
			end
			local yawDeg = BuildingGeometry.QuantizeYaw30(BuildingGeometry.ExtractYawDegrees(input.RequestedCFrame))
			authoritativeCF = CFrame.new(hit.Position) * CFrame.Angles(0, math.rad(yawDeg), 0)
			resolvedMount = "Ceiling"
			resolvedParentUid = hostEntry.Piece.Uid
			excludeOverlap = { hostEntry.Model }
		else
			local lookVec = input.RequestedCFrame.LookVector
			local horizLook = Vector3.new(lookVec.X, 0, lookVec.Z)
			if horizLook.Magnitude < 0.05 then
				horizLook = Vector3.new(0, 0, -1)
			else
				horizLook = horizLook.Unit
			end
			local hit = raycastDefenseSurface(
				input.RequestedCFrame.Position + horizLook * 1.2,
				-horizLook * 3.2,
				input.Character
			)
			if hit == nil or math.abs(hit.Normal.Y) > 0.35 then
				return {
					Allowed = false,
					Reason = "Ловушка-дробовик крепится на стену или потолок",
				}
			end
			local hostEntry = findPlayerStructureEntryFromPart(hit.Instance, input.PlayerRecords)
			if hostEntry == nil or hostEntry.Model.Parent == nil then
				return {
					Allowed = false,
					Reason = "Крепление возможно только на свои стены",
				}
			end
			local hostCfg = BuildingConfig.Pieces[hostEntry.Piece.PieceType]
			local hostCanonical = BuildingGeometry.CanonicalPieceType(hostEntry.Piece.PieceType)
			if hostCfg == nil or hostCfg.Category ~= "Wall" or hostCanonical == "quarter_wall" then
				return {
					Allowed = false,
					Reason = "Для настенного крепления требуется стена",
				}
			end
			local horizNormal = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
			if horizNormal.Magnitude < 0.05 then
				return { Allowed = false, Reason = "Некорректная нормаль стены" }
			end
			horizNormal = horizNormal.Unit
			authoritativeCF = CFrame.lookAt(hit.Position, hit.Position + horizNormal)
			resolvedMount = "Wall"
			resolvedParentUid = hostEntry.Piece.Uid
			excludeOverlap = { hostEntry.Model }
		end
	end

	local maxAllowedDistance = BuildingConfig.MaxBuildDistance + Types.PING_DISTANCE_TOLERANCE
	if (input.HrpPosition - authoritativeCF.Position).Magnitude > maxAllowedDistance then
		return { Allowed = false, Reason = "Target out of build range" }
	end

	if PlacementChecks.IsInRaidOutpostZone(pieceType, authoritativeCF) then
		return {
			Allowed = false,
			Reason = "Установка защиты в зоне рейд-кибитки (RaidOutpostZone) запрещена",
		}
	end

	for _, existing in input.PlayerRecords do
		if existing.Model.Parent == nil then
			continue
		end
		local existingType = BuildingGeometry.CanonicalPieceType(existing.Piece.PieceType)
		local existingCfg = BuildingConfig.Pieces[existingType]
		if existingCfg ~= nil and existingCfg.IsDefense == true then
			local dist = (existing.CFrame.Position - authoritativeCF.Position).Magnitude
			local isLogicPiece = pieceType == "hbhf_sensor"
				or pieceType == "smart_door"
				or existingType == "hbhf_sensor"
				or existingType == "smart_door"
			if isLogicPiece then
				if pieceType == existingType and dist < 1.2 then
					return {
						Allowed = false,
						Reason = "Слишком близко к такому же модулю",
					}
				end
			elseif pieceType == "auto_turret" and existingType == "auto_turret" then
				if dist < Config.MIN_TURRET_DISTANCE then
					return {
						Allowed = false,
						Reason = "Слишком близко к другой турели (интерференция)",
					}
				end
			elseif
				(pieceType == "auto_turret" and existingType == "shotgun_trap")
				or (pieceType == "shotgun_trap" and existingType == "auto_turret")
			then
				if dist < Config.MIN_TRAP_DISTANCE then
					return {
						Allowed = false,
						Reason = "Слишком близко к другой турели (интерференция)",
					}
				end
			elseif pieceType == "shotgun_trap" and existingType == "shotgun_trap" then
				if dist < Config.MIN_TRAP_DISTANCE then
					return {
						Allowed = false,
						Reason = "Слишком близко к другой ловушке-дробовику",
					}
				end
			elseif dist < DEFENSE_MIN_SPACING then
				return {
					Allowed = false,
					Reason = "Слишком близко к другой ловушке или турели",
				}
			end
		end
	end

	local worldSocketKey = Sockets.GetWorldSocketKeyForPiece(pieceType, authoritativeCF)
	if input.OccupiedWorldKeys[worldSocketKey] ~= nil then
		return { Allowed = false, Reason = "Позиция уже занята другой защитой" }
	end

	local overlap =
		PlacementChecks.CheckWorldOverlap(pieceType, authoritativeCF, excludeOverlap, false, false, resolvedMount)
	if not overlap.Allowed then
		return { Allowed = false, Reason = overlap.Reason or "Overlap blocked" }
	end

	local finalRotY = BuildingGeometry.QuantizeYaw30(BuildingGeometry.ExtractYawDegrees(authoritativeCF))
	return {
		Allowed = true,
		AuthoritativeCFrame = authoritativeCF,
		ResolvedParentUid = resolvedParentUid,
		ResolvedSocketId = nil,
		ResolvedSlotKey = nil,
		ResolvedMountSurface = resolvedMount,
		WorldSocketKey = worldSocketKey,
		RotY = finalRotY,
	}
end

DefensePlacement.ValidateDefensePlacement = validateDefensePlacement

return DefensePlacement
