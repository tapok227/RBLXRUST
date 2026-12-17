--!strict
-- Remote-обработчики строительства: постановка, улучшение, снос.
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Defenses = require(ReplicatedStorage.Shared.configs.Defenses)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local Net = require(ReplicatedStorage.Shared.Net)
local BuildingValidator = require(ServerScriptService.Server.Services.BuildingValidator)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local CraftingService = require(ServerScriptService.Server.Services.CraftingService)
local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local BaseState = require(ServerScriptService.Server.Services.Base.BaseState)
local BasePieces = require(ServerScriptService.Server.Services.Base.BasePieces)

type BuildTier = Types.BuildTier
type SavedBuildPiece = Types.SavedBuildPiece
type BaseServiceApi = BaseState.BaseServiceApi

local BUILD_ACTION_COOLDOWN = BaseState.BUILD_ACTION_COOLDOWN
local REQUIRED_WB_BY_PIECE = BaseState.REQUIRED_WB_BY_PIECE
local spawnedByPlayer = BaseState.SpawnedByPlayer
local recordsByUid = BaseState.RecordsByUid
local occupiedSockets = BaseState.OccupiedSockets
local occupiedWorldKeys = BaseState.OccupiedWorldKeys
local lastBuildActionTime = BaseState.LastBuildActionTime
local sendBuildFeedback = BaseState.SendBuildFeedback
local syncBaseState = BaseState.SyncBaseState
local costMapToBatch = BaseState.CostMapToBatch
local recalculateAndSyncBaseTier = BasePieces.RecalculateAndSyncBaseTier
local cleanupPieceRuntime = BasePieces.CleanupPieceRuntime
local spawnPieceForPlayer = BasePieces.SpawnPieceForPlayer

-- API BaseService приходит через Bind (прямой require дал бы цикл).
local BaseService: BaseServiceApi = nil :: any

local BuildRemotes = {}

function BuildRemotes.Bind(service: BaseServiceApi)
	BaseService = service
end

local function onBuildPlaceRequest(
	player: Player,
	pieceTypeAny: any,
	targetCFrameAny: any,
	parentUidAny: any,
	socketIdAny: any,
	rotStepAny: any,
	mountSurfaceAny: any
)
	if player:GetAttribute("InRaid") == true then
		return
	end
	if not SecurityService.CheckRateLimit(player, Net.Events.BuildPlaceRequest) then
		return
	end
	if
		not BaseService.CanBuild(player)
		or DataService.IsTeleporting(player)
		or SecurityService.IsTransactionLocked(player)
	then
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

	local mountSurfaceHint: Types.DefenseMountSurface? = nil
	if mountSurfaceAny == "Floor" or mountSurfaceAny == "Wall" or mountSurfaceAny == "Ceiling" then
		mountSurfaceHint = mountSurfaceAny :: Types.DefenseMountSurface
	end

	local _, hrp = SecurityService.GetAliveCharacterRoot(player)
	if not hrp then
		return
	end

	SecurityService.RunLocked(player, "BuildPlace", function()
		if not BaseService.CanBuild(player) then
			return
		end
		local character, innerHrp = SecurityService.GetAliveCharacterRoot(player)
		if not innerHrp then
			return
		end

		local now = os.clock()
		local prevAction = lastBuildActionTime[player]
		if prevAction ~= nil and (now - prevAction) < BUILD_ACTION_COOLDOWN then
			return
		end

		local data = DataService.GetData(player)
		if data == nil or #data.Base.Pieces >= BuildingConfig.MaxPiecesPerBase then
			return
		end

		local playerRecords = spawnedByPlayer[player]
		if playerRecords == nil then
			playerRecords = {}
			spawnedByPlayer[player] = playerRecords
		end

		local validation = BuildingValidator.ValidatePlacement({
			Player = player,
			Character = character,
			HrpPosition = innerHrp.Position,
			PieceType = pieceType,
			RequestedCFrame = requestedCF,
			ParentUid = parentUid,
			SocketId = socketId,
			ExplicitRotStep = explicitRotStep,
			MountSurface = mountSurfaceHint,
			PlayerRecords = (playerRecords :: any) :: { [string]: BuildingValidator.LivePieceEntry },
			AllRecordsByUid = (recordsByUid :: any) :: { [string]: BuildingValidator.LivePieceEntry },
			OccupiedSockets = occupiedSockets,
			OccupiedWorldKeys = occupiedWorldKeys,
			BasePieces = data.Base.Pieces,
			PlayerBaseTier = data.Base.BaseTier,
		})

		if not validation.Allowed or validation.AuthoritativeCFrame == nil then
			sendBuildFeedback(
				player,
				false,
				validation.Reason or "Нельзя установить объект здесь",
				data.Base.BaseTier
			)
			return
		end

		local equippedSlotIdx = InventoryService.GetEquippedSlot(player)
		local equippedSlot = InventoryService.GetEquippedItem(player)
		local isDeployableItem = pieceConfig.IsDefense == true
			or pieceType == "tool_cupboard"
			or pieceType == "workbench_1"
			or pieceType == "workbench_2"
			or pieceType == "workbench_3"
			or pieceType == "research_table"
		local isUsingEquippedDeployableItem = isDeployableItem
			and equippedSlot ~= nil
			and BuildingGeometry.CanonicalPieceType(equippedSlot.Id) == pieceType
			and equippedSlot.Count > 0

		local isCreative = CreativeService.IsCreative(player)
		if not isCreative then
			if isUsingEquippedDeployableItem then
				if not InventoryService.ConsumeSlot(player, equippedSlotIdx, 1) then
					sendBuildFeedback(player, false, "Недостаточно предметов", data.Base.BaseTier)
					return
				end
			else
				if pieceConfig.IsDefense == true then
					local reqWb = REQUIRED_WB_BY_PIECE[pieceType] or 0
					if reqWb > 0 and CraftingService.GetPlayerWorkbenchTier(player, true) < reqWb then
						sendBuildFeedback(
							player,
							false,
							string.format(
								"Требуется верстак Lv.%d рядом или предмет в слоте",
								reqWb
							),
							data.Base.BaseTier
						)
						return
					end
				end
				if not InventoryService.RemoveItems(player, costMapToBatch(pieceConfig.Cost)) then
					sendBuildFeedback(player, false, "Недостаточно ресурсов", data.Base.BaseTier)
					return
				end
			end
		end

		lastBuildActionTime[player] = now
		local pos = validation.AuthoritativeCFrame.Position
		local rotY = validation.RotY
			or BuildingGeometry.QuantizeYaw30(BuildingGeometry.ExtractYawDegrees(validation.AuthoritativeCFrame))

		local newPiece: SavedBuildPiece = {
			Uid = HttpService:GenerateGUID(false),
			PieceType = pieceType,
			Tier = "wood",
			PosX = pos.X,
			PosY = pos.Y,
			PosZ = pos.Z,
			RotY = rotY,
			ParentUid = validation.ResolvedParentUid,
			AnchorUid = validation.ResolvedParentUid,
			SocketId = validation.ResolvedSocketId,
			MountSurface = validation.ResolvedMountSurface,
			Hp = pieceConfig.BaseHp,
			LastDamagedAt = 0,
			Storage = if pieceConfig.StorageSlots ~= nil then {} else nil,
		}

		table.insert(data.Base.Pieces, newPiece)
		spawnPieceForPlayer(player, newPiece)
		recalculateAndSyncBaseTier(player)
		syncBaseState(player)
	end)
end

local function onBuildUpgradeRequest(player: Player, uidAny: any, targetTierAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.BuildUpgradeRequest) then
		return
	end
	if
		not BaseService.CanBuild(player)
		or DataService.IsTeleporting(player)
		or SecurityService.IsTransactionLocked(player)
	then
		return
	end
	if not SecurityService.IsValidString(uidAny, 1, 64) or not SecurityService.IsValidString(targetTierAny, 1, 32) then
		return
	end
	local targetTier = targetTierAny :: BuildTier
	local targetTierConfig = BuildingConfig.Tiers[targetTier]
	if targetTierConfig == nil then
		return
	end
	local uid = uidAny :: string
	if SecurityService.GetAliveCharacterRoot(player) == nil then
		return
	end

	SecurityService.RunLocked(player, "BuildUpgrade", function()
		if not BaseService.CanBuild(player) then
			return
		end
		local _, innerHrp = SecurityService.GetAliveCharacterRoot(player)
		if not innerHrp then
			return
		end

		local now = os.clock()
		local prevAction = lastBuildActionTime[player]
		if prevAction ~= nil and (now - prevAction) < BUILD_ACTION_COOLDOWN then
			return
		end

		local data = DataService.GetData(player)
		local record = recordsByUid[uid]
		if data == nil or record == nil or record.Owner ~= player or not record.Model.Parent then
			return
		end

		if
			(innerHrp.Position - record.CFrame.Position).Magnitude
			> BuildingConfig.MaxBuildDistance + Types.PING_DISTANCE_TOLERANCE
		then
			return
		end

		local targetPiece = record.Piece
		local pieceConfig = BuildingConfig.Pieces[targetPiece.PieceType]
		local currentTierConfig = BuildingConfig.Tiers[targetPiece.Tier]
		if pieceConfig == nil or not pieceConfig.Upgradeable or currentTierConfig == nil then
			return
		end

		if
			targetTierConfig.Rank <= currentTierConfig.Rank
			or BuildingConfig.GetNextTier(targetPiece.Tier) ~= targetTier
		then
			return
		end

		local attrDamaged = record.Model:GetAttribute("LastDamagedAt")
		local lastDamagedAt = math.max(
			targetPiece.LastDamagedAt or 0,
			record.LastDamagedAt or 0,
			if typeof(attrDamaged) == "number" then attrDamaged else 0
		)
		if lastDamagedAt > 0 and (now - lastDamagedAt) < BuildingConfig.UpgradeRaidBlockSeconds then
			return
		end

		if not CreativeService.IsCreative(player) then
			if
				targetTierConfig.UpgradeCost == nil
				or not InventoryService.RemoveItems(player, costMapToBatch(targetTierConfig.UpgradeCost))
			then
				return
			end
		elseif targetTierConfig.UpgradeCost == nil then
			return
		end

		lastBuildActionTime[player] = now
		local maxHp = BuildingGeometry.ComputeMaxHp(targetPiece.PieceType, targetTier)
		targetPiece.Tier = targetTier
		targetPiece.Hp = maxHp

		BuildingGeometry.ApplyTierVisuals(record.Model, targetPiece.PieceType, targetTier)
		BuildingGeometry.ApplyWearVisuals(record.Model, targetPiece.PieceType, targetTier, maxHp, maxHp)
		record.Model:SetAttribute("Tier", targetTier)
		record.Model:SetAttribute("Health", maxHp)
		record.Model:SetAttribute("Hp", maxHp)
		record.Model:SetAttribute("MaxHealth", maxHp)
		record.Model:SetAttribute("MaxHp", maxHp)

		recalculateAndSyncBaseTier(player)
		syncBaseState(player)
	end)
end

local function onBuildDemolishRequest(player: Player, uidAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.BuildDemolishRequest) then
		return
	end
	if
		not BaseService.CanBuild(player)
		or DataService.IsTeleporting(player)
		or SecurityService.IsTransactionLocked(player)
	then
		return
	end
	if not SecurityService.IsValidString(uidAny, 1, 64) or SecurityService.GetAliveCharacterRoot(player) == nil then
		return
	end
	local uid = uidAny :: string

	SecurityService.RunLocked(player, "BuildDemolish", function()
		if not BaseService.CanBuild(player) then
			return
		end
		local _, innerHrp = SecurityService.GetAliveCharacterRoot(player)
		if not innerHrp then
			return
		end

		local now = os.clock()
		local prevAction = lastBuildActionTime[player]
		if prevAction ~= nil and (now - prevAction) < BUILD_ACTION_COOLDOWN then
			return
		end

		local data = DataService.GetData(player)
		local record = recordsByUid[uid]
		if data == nil or record == nil or record.Owner ~= player then
			return
		end
		if
			(innerHrp.Position - record.CFrame.Position).Magnitude
			> BuildingConfig.MaxBuildDistance + Types.PING_DISTANCE_TOLERANCE
		then
			return
		end

		local targetIndex: number? = nil
		for index, piece in data.Base.Pieces do
			if piece.Uid == uid then
				targetIndex = index
				break
			end
		end
		if targetIndex == nil then
			return
		end

		local canonicalRemoved = BuildingGeometry.CanonicalPieceType(record.Piece.PieceType)
		local removedConfig = BuildingConfig.Pieces[canonicalRemoved]
		local playerRecords = spawnedByPlayer[player]
		if removedConfig ~= nil and removedConfig.Category == "Stairs" and playerRecords ~= nil then
			local reachOk, reachReason = BuildingValidator.CheckMaxWallsToTC(
				(playerRecords :: any) :: { [string]: BuildingValidator.LivePieceEntry },
				occupiedSockets,
				nil,
				uid
			)
			if not reachOk then
				sendBuildFeedback(
					player,
					false,
					reachReason
						or "Нельзя снести лестницу: превышен лимит слоёв стен до TC",
					data.Base.BaseTier
				)
				return
			end
		end

		local unsupportedDependents = BuildingValidator.FindUnsupportedPieces(data.Base.Pieces, { [uid] = true })
		if #unsupportedDependents > 0 then
			sendBuildFeedback(
				player,
				false,
				string.format(
					"Сначала снесите верхние/зависимые элементы (%d шт.)",
					#unsupportedDependents
				),
				data.Base.BaseTier
			)
			return
		end

		local isDefense = Defenses.Get(canonicalRemoved) ~= nil
		if isDefense then
			if not InventoryService.CanCraftTransaction(player, {}, canonicalRemoved, 1) then
				sendBuildFeedback(
					player,
					false,
					"Освободите слот в инвентаре для снятия защиты",
					data.Base.BaseTier
				)
				return
			end
		end

		lastBuildActionTime[player] = now
		if isDefense then
			InventoryService.AddItem(player, canonicalRemoved, 1)
			if type(record.Piece.Storage) == "table" then
				for _, slot in record.Piece.Storage do
					if
						type(slot) == "table"
						and type(slot.Id) == "string"
						and type(slot.Count) == "number"
						and slot.Count > 0
					then
						InventoryService.AddItem(player, slot.Id, math.floor(slot.Count))
					end
				end
				record.Piece.Storage = nil
			end
		end

		if playerRecords ~= nil then
			playerRecords[uid] = nil
		end
		cleanupPieceRuntime(record)
		table.remove(data.Base.Pieces, targetIndex)
		recalculateAndSyncBaseTier(player)
		syncBaseState(player)
	end)
end

BuildRemotes.OnBuildPlaceRequest = onBuildPlaceRequest
BuildRemotes.OnBuildUpgradeRequest = onBuildUpgradeRequest
BuildRemotes.OnBuildDemolishRequest = onBuildDemolishRequest

return BuildRemotes
