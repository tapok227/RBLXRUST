--!strict
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local Explosives = require(ReplicatedStorage.Shared.configs.Explosives)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseService = require(ServerScriptService.Server.Services.BaseService)
local BuildingValidator = require(ServerScriptService.Server.Services.BuildingValidator)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local RaidExplosives = require(ServerScriptService.Server.Services.Raid.RaidExplosives)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local RaidState = require(ServerScriptService.Server.Services.Raid.RaidState)
local RaidPieces = require(ServerScriptService.Server.Services.Raid.RaidPieces)

type SavedBuildPiece = Types.SavedBuildPiece
type RaiderPieceRecord = RaidState.RaiderPieceRecord
type ActiveExplosiveRecord = RaidState.ActiveExplosiveRecord

local getOrCreateFolder = RaidState.GetOrCreateFolder
local getAliveCharacterParts = RaidState.GetAliveCharacterParts
local closestPointOnModel = RaidState.ClosestPointOnModel
local costMapToBatch = RaidState.CostMapToBatch
local sendBuildFeedback = RaidState.SendBuildFeedback
local RAID_STRUCTURES_FOLDER_NAME = RaidState.RAID_STRUCTURES_FOLDER_NAME
local RAID_OUTPOST_STRUCTURES_FOLDER_NAME = RaidState.RAID_OUTPOST_STRUCTURES_FOLDER_NAME
local EXPLOSIVE_PLACE_COOLDOWN = RaidState.EXPLOSIVE_PLACE_COOLDOWN
local MAX_HIT_SURFACE_OFFSET = RaidState.MAX_HIT_SURFACE_OFFSET
local activeSessions = RaidState.ActiveSessions
local lastExplosivePlaceTime = RaidState.LastExplosivePlaceTime

local getExplosionDeps = RaidPieces.GetExplosionDeps

local RaidPlacement = {}

local function onRaidBuildPlaceRequest(
	player: Player,
	pieceTypeAny: any,
	targetCFrameAny: any,
	parentUidAny: any,
	socketIdAny: any,
	rotStepAny: any
)
	local session = activeSessions[player]
	if session == nil or session.Extracting then
		return
	end
	if not SecurityService.CheckRateLimit(player, Net.Events.BuildPlaceRequest) then
		return
	end
	if DataService.IsTeleporting(player) or SecurityService.IsTransactionLocked(player) then
		return
	end
	if not SecurityService.IsValidString(pieceTypeAny, 1, 32) then
		return
	end
	local pieceType = BuildingGeometry.CanonicalPieceType(pieceTypeAny :: string)
	local pieceConfig = BuildingConfig.Pieces[pieceType]
	if pieceConfig == nil or not SecurityService.IsValidCFrame(targetCFrameAny, 2000) then
		return
	end
	local requestedCF = targetCFrameAny :: CFrame

	local parentUid: string? = nil
	local socketId: string? = nil
	if parentUidAny ~= nil or socketIdAny ~= nil then
		if
			not SecurityService.IsValidString(parentUidAny, 1, 64)
			or not SecurityService.IsValidString(socketIdAny, 1, 32)
		then
			return
		end
		parentUid = parentUidAny :: string
		socketId = socketIdAny :: string
	end

	local explicitRotStep: number? = nil
	if rotStepAny ~= nil then
		if not SecurityService.IsValidInteger(rotStepAny, 0, 32) then
			return
		end
		explicitRotStep = rotStepAny :: number
	end

	SecurityService.RunLocked(player, "RaidBuildPlace", function()
		if activeSessions[player] ~= session or session.Extracting or DataService.GetData(player) == nil then
			return
		end
		local character, hrp = SecurityService.GetAliveCharacterRoot(player)
		if hrp == nil then
			return
		end

		local basePieces: { SavedBuildPiece } = {}
		for _, rec in session.RaiderPieces do
			table.insert(basePieces, rec.Piece)
		end

		local validation = BuildingValidator.ValidatePlacement({
			Player = player,
			Character = character,
			HrpPosition = hrp.Position,
			PieceType = pieceType,
			RequestedCFrame = requestedCF,
			ParentUid = parentUid,
			SocketId = socketId,
			ExplicitRotStep = explicitRotStep,
			PlayerRecords = (session.RaiderPieces :: any) :: { [string]: BuildingValidator.LivePieceEntry },
			AllRecordsByUid = (session.RaiderPieces :: any) :: { [string]: BuildingValidator.LivePieceEntry },
			OccupiedSockets = session.RaiderOccupiedSockets,
			OccupiedWorldKeys = session.RaiderOccupiedWorldKeys,
			BasePieces = basePieces,
			PlayerBaseTier = BaseService.GetPlayerBaseTier(player),
			IsRaidMode = true,
		})

		if not validation.Allowed or validation.AuthoritativeCFrame == nil then
			sendBuildFeedback(
				player,
				false,
				validation.Reason or "Нельзя установить объект здесь"
			)
			return
		end

		local costBatch = costMapToBatch(pieceConfig.Cost)
		if #costBatch > 0 and not InventoryService.RemoveItems(player, costBatch) then
			sendBuildFeedback(player, false, "Недостаточно ресурсов")
			return
		end

		local authCF = validation.AuthoritativeCFrame
		local uid = HttpService:GenerateGUID(false)
		local rotY = validation.RotY or BuildingGeometry.QuantizeYaw30(BuildingGeometry.ExtractYawDegrees(authCF))
		local maxHp = BuildingGeometry.ComputeMaxHp(pieceType, "wood")

		local newPiece: SavedBuildPiece = {
			Uid = uid,
			PieceType = pieceType,
			Tier = "wood",
			PosX = authCF.Position.X,
			PosY = authCF.Position.Y,
			PosZ = authCF.Position.Z,
			RotY = rotY,
			ParentUid = validation.ResolvedParentUid,
			AnchorUid = validation.ResolvedParentUid,
			SocketId = validation.ResolvedSocketId,
			Hp = maxHp,
			LastDamagedAt = 0,
		}

		local outpostFolder = getOrCreateFolder(RAID_OUTPOST_STRUCTURES_FOLDER_NAME)
		local model = BuildingGeometry.CreateModel(
			pieceType,
			authCF,
			false,
			string.format("RaidOutpost_%s_%s", pieceType, string.sub(uid, 1, 8))
		)
		BuildingGeometry.ApplyTierVisuals(model, pieceType, "wood")
		model:SetAttribute("BuildUid", uid)
		model:SetAttribute("PieceType", pieceType)
		model:SetAttribute("Tier", "wood")
		model:SetAttribute("OwnerUserId", player.UserId)
		model:SetAttribute("Health", maxHp)
		model:SetAttribute("MaxHealth", maxHp)
		model:SetAttribute("IsRaidOutpostPiece", true)
		model.Parent = outpostFolder

		local record: RaiderPieceRecord = {
			Owner = player,
			Piece = newPiece,
			Model = model,
			CFrame = authCF,
		}
		session.RaiderPieces[uid] = record
		BuildingValidator.RegisterOccupationsForRecord(
			(record :: any) :: BuildingValidator.LivePieceEntry,
			(session.RaiderPieces :: any) :: { [string]: BuildingValidator.LivePieceEntry },
			session.RaiderOccupiedSockets,
			session.RaiderOccupiedWorldKeys
		)
	end)
end

local function hasClearPlantLineOfSight(
	fromPos: Vector3,
	targetPos: Vector3,
	character: Model,
	targetModel: Model
): boolean
	local delta = targetPos - fromPos
	if delta.Magnitude <= 0.1 then
		return true
	end
	local exclude: { Instance } = { character, targetModel }
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = exclude

	for _ = 1, 6 do
		local hit = Workspace:Raycast(fromPos, delta, params)
		if hit == nil then
			return true
		end
		if hit.Instance:IsDescendantOf(targetModel) then
			return true
		end
		if hit.Instance.CanCollide == false and not hit.Instance:IsA("Terrain") then
			table.insert(exclude, hit.Instance)
			params.FilterDescendantsInstances = exclude
		else
			return false
		end
	end
	return false
end

local function onPlaceExplosiveRequest(player: Player, requestAny: any, legacyHitPositionAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.PlaceExplosiveRequest) then
		return
	end
	local session = activeSessions[player]
	if session == nil or session.Extracting or os.clock() >= session.StartTime + session.Duration then
		return
	end
	if
		DataService.IsTransferLocked(player)
		or DataService.IsTeleporting(player)
		or SecurityService.IsTransactionLocked(player)
	then
		return
	end
	if DataService.GetData(player) == nil then
		return
	end

	local targetUid: string
	local hitPosition: Vector3
	local requestedExplosiveId: string? = nil

	if Types.IsValidExplosionRequest(requestAny) then
		local req = requestAny :: Types.ExplosionRequest
		targetUid = req.TargetUid
		hitPosition = req.HitPosition
		requestedExplosiveId = req.ExplosiveId
	elseif
		SecurityService.IsValidString(requestAny, 1, 64) and SecurityService.IsValidVector3(legacyHitPositionAny)
	then
		targetUid = requestAny :: string
		hitPosition = legacyHitPositionAny :: Vector3
	else
		return
	end

	local targetRecord = session.Pieces[targetUid]
	if targetRecord == nil or not targetRecord.Model.Parent then
		return
	end

	local character, hrp, _ = getAliveCharacterParts(player)
	if character == nil or hrp == nil then
		return
	end

	local clampedPos = closestPointOnModel(targetRecord.Model, hitPosition)
	if (hitPosition - clampedPos).Magnitude > MAX_HIT_SURFACE_OFFSET then
		return
	end
	if (hrp.Position - clampedPos).Magnitude > Types.MAX_EXPLOSIVE_PLACE_DISTANCE then
		return
	end
	if not hasClearPlantLineOfSight(hrp.Position, clampedPos, character, targetRecord.Model) then
		return
	end

	SecurityService.RunLocked(player, "PlaceExplosive", function()
		if
			activeSessions[player] ~= session
			or session.Extracting
			or os.clock() >= session.StartTime + session.Duration
			or DataService.IsTransferLocked(player)
			or DataService.GetData(player) == nil
			or session.Pieces[targetUid] ~= targetRecord
			or not targetRecord.Model.Parent
		then
			return
		end

		local innerChar, innerHrp, _ = getAliveCharacterParts(player)
		if innerChar == nil or innerHrp == nil then
			return
		end
		if (innerHrp.Position - clampedPos).Magnitude > Types.MAX_EXPLOSIVE_PLACE_DISTANCE then
			return
		end
		if not hasClearPlantLineOfSight(innerHrp.Position, clampedPos, innerChar, targetRecord.Model) then
			return
		end

		local now = os.clock()
		local prevPlace = lastExplosivePlaceTime[player]
		if prevPlace ~= nil and (now - prevPlace) < EXPLOSIVE_PLACE_COOLDOWN then
			return
		end

		local equippedSlot = InventoryService.GetEquippedSlot(player)
		local slotData = InventoryService.GetSlot(player, equippedSlot)
		if slotData == nil or slotData.Count <= 0 then
			return
		end
		if requestedExplosiveId ~= nil and slotData.Id ~= requestedExplosiveId then
			return
		end

		local explosiveCfg = Explosives[slotData.Id]
		if explosiveCfg == nil then
			return
		end

		local explosiveId = slotData.Id
		if not InventoryService.ConsumeSlot(player, equippedSlot, 1) then
			return
		end
		lastExplosivePlaceTime[player] = now
		local expValues = Config.Raid.ExplosiveScrapValues :: { [string]: number }
		session.RaiderSpentScrapValue += (expValues[explosiveId] or 0)

		local toPlayer = innerHrp.Position - clampedPos
		local nudge = if toPlayer.Magnitude > 0.05 then toPlayer.Unit * 0.3 else Vector3.new(0, 0.3, 0)
		local blastOrigin = clampedPos + nudge

		local visualPart, timerLabel = RaidExplosives.CreateExplosiveVisual(
			blastOrigin,
			explosiveId,
			getOrCreateFolder(RAID_STRUCTURES_FOLDER_NAME)
		)
		local detonateAt = os.clock() + explosiveCfg.FuseTime
		local explosiveRecord: ActiveExplosiveRecord = {
			Part = visualPart,
			Label = timerLabel,
			CancelFlag = false,
			DetonateAt = detonateAt,
		}
		table.insert(session.ActiveExplosives, explosiveRecord)

		task.spawn(function()
			while not explosiveRecord.CancelFlag and activeSessions[player] == session do
				local remaining = detonateAt - os.clock()
				if remaining <= 0 then
					break
				end
				local recordLabel = explosiveRecord.Label
				if recordLabel and recordLabel.Parent then
					recordLabel.Text = string.format("%.1fs", remaining)
				end
				task.wait(0.1)
			end

			if
				not explosiveRecord.CancelFlag
				and activeSessions[player] == session
				and os.clock() >= (explosiveRecord.DetonateAt - 0.05)
			then
				RaidExplosives.DetonateExplosive(session, explosiveRecord, blastOrigin, explosiveId, getExplosionDeps())
			elseif explosiveRecord.Part.Parent then
				explosiveRecord.Part:Destroy()
			end
		end)
	end)
end

RaidPlacement.OnRaidBuildPlaceRequest = onRaidBuildPlaceRequest
RaidPlacement.HasClearPlantLineOfSight = hasClearPlantLineOfSight
RaidPlacement.OnPlaceExplosiveRequest = onPlaceExplosiveRequest

return RaidPlacement
