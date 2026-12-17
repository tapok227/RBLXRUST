--!strict
-- Remote-обработчик ремонта постройки молотком (включая QA-цели).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseUpkeep = require(ServerScriptService.Server.Services.Base.BaseUpkeep)
local DataService = require(ServerScriptService.Server.Services.DataService)
local DefenseService = require(ServerScriptService.Server.Services.DefenseService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local BaseState = require(ServerScriptService.Server.Services.Base.BaseState)
local BasePieces = require(ServerScriptService.Server.Services.Base.BasePieces)

type BuildTier = Types.BuildTier
type BaseServiceApi = BaseState.BaseServiceApi

local BUILD_ACTION_COOLDOWN = BaseState.BUILD_ACTION_COOLDOWN
local REPAIR_HAMMER_COOLDOWN = BaseState.REPAIR_HAMMER_COOLDOWN
local UPKEEP_ALLOWED_SET = BaseState.UPKEEP_ALLOWED_SET
local recordsByUid = BaseState.RecordsByUid
local lastBuildActionTime = BaseState.LastBuildActionTime
local sendBuildFeedback = BaseState.SendBuildFeedback
local syncBaseState = BaseState.SyncBaseState
local costMapToBatch = BaseState.CostMapToBatch
local syncToolCupboardForPlayer = BasePieces.SyncToolCupboardForPlayer

-- API BaseService приходит через Bind (прямой require дал бы цикл).
local BaseService: BaseServiceApi = nil :: any

local RepairRemote = {}

function RepairRemote.Bind(service: BaseServiceApi)
	BaseService = service
end

local function findQaRepairTargetByUid(uid: string): Model?
	local qaFolder = Workspace:FindFirstChild("QA_TestArena")
	if qaFolder == nil then
		return nil
	end
	for _, desc in qaFolder:GetDescendants() do
		if
			desc:IsA("Model")
			and desc:GetAttribute("IsQaRepairTarget") == true
			and desc:GetAttribute("BuildUid") == uid
		then
			return desc
		end
	end
	return nil
end

local function onBuildRepairRequest(player: Player, uidAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.BuildRepairRequest) then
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

	SecurityService.RunLocked(player, "BuildRepair", function()
		if not BaseService.CanBuild(player) then
			return
		end
		local _, innerHrp = SecurityService.GetAliveCharacterRoot(player)
		if not innerHrp then
			return
		end

		local equipped = InventoryService.GetEquippedItem(player)
		local isRepairHammer = equipped ~= nil and equipped.Id == "repair_hammer"
		local cooldown = if isRepairHammer then REPAIR_HAMMER_COOLDOWN else BUILD_ACTION_COOLDOWN

		local now = os.clock()
		local prevAction = lastBuildActionTime[player]
		if prevAction ~= nil and (now - prevAction) < cooldown then
			return
		end

		local data = DataService.GetData(player)
		local record = recordsByUid[uid]
		if record == nil then
			if isRepairHammer then
				local qaModel = findQaRepairTargetByUid(uid)
				if qaModel ~= nil and qaModel.Parent ~= nil then
					if
						(innerHrp.Position - qaModel:GetPivot().Position).Magnitude
						> BuildingConfig.MaxBuildDistance + Types.PING_DISTANCE_TOLERANCE
					then
						return
					end
					local pTypeAttr = qaModel:GetAttribute("PieceType")
					local tierAttr = qaModel:GetAttribute("Tier")
					local hpAttr = qaModel:GetAttribute("Health") or qaModel:GetAttribute("Hp")
					local maxHpAttr = qaModel:GetAttribute("MaxHealth") or qaModel:GetAttribute("MaxHp")
					if
						typeof(pTypeAttr) == "string"
						and typeof(tierAttr) == "string"
						and typeof(hpAttr) == "number"
						and typeof(maxHpAttr) == "number"
						and maxHpAttr > 0
						and hpAttr < maxHpAttr
					then
						local canonicalQa = BuildingGeometry.CanonicalPieceType(pTypeAttr)
						local tierQa = tierAttr :: BuildTier
						local healAmt = math.max(1, math.ceil(maxHpAttr * 0.25))
						local newHp = math.min(maxHpAttr, hpAttr + healAmt)
						lastBuildActionTime[player] = now
						qaModel:SetAttribute("Health", newHp)
						qaModel:SetAttribute("Hp", newHp)
						BuildingGeometry.ApplyWearVisuals(qaModel, canonicalQa, tierQa, newHp, maxHpAttr)
						sendBuildFeedback(
							player,
							true,
							string.format("QA стена отремонтирована (%d/%d HP)", newHp, maxHpAttr),
							if data ~= nil then data.Base.BaseTier else 0
						)
					end
				end
			end
			return
		end

		if data == nil or record.Owner ~= player or not record.Model.Parent then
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
		if pieceConfig == nil then
			return
		end

		local maxHp = BuildingGeometry.ComputeMaxHp(targetPiece.PieceType, targetPiece.Tier)
		if targetPiece.Hp >= maxHp then
			return
		end

		local attrDamaged = record.Model:GetAttribute("LastDamagedAt")
		local lastDamagedAt = math.max(
			targetPiece.LastDamagedAt or 0,
			record.LastDamagedAt or 0,
			if typeof(attrDamaged) == "number" then attrDamaged else 0
		)
		if lastDamagedAt > 0 and (now - lastDamagedAt) < BuildingConfig.UpgradeRaidBlockSeconds then
			sendBuildFeedback(
				player,
				false,
				"Нельзя чинить сразу после урона (30 сек блок)",
				data.Base.BaseTier
			)
			return
		end

		local isCreative = CreativeService.IsCreative(player)
		if isRepairHammer then
			local tcPiece = BaseUpkeep.FindToolCupboardPiece(data.Base.Pieces)
			if tcPiece == nil and not isCreative then
				sendBuildFeedback(
					player,
					false,
					"Для ремонта молотком нужен Шкаф (TC)",
					data.Base.BaseTier
				)
				return
			end

			local healAmount = math.max(1, math.ceil(maxHp * 0.25))
			local actualHeal = math.min(healAmount, maxHp - targetPiece.Hp)
			if not isCreative and tcPiece ~= nil then
				local healRatio = math.clamp(actualHeal / math.max(1, maxHp), 0.01, 1.0)
				local repairCostMap: { [string]: number } = {}
				for resId, costCount in pieceConfig.Cost do
					if UPKEEP_ALLOWED_SET[resId] then
						local amt = math.max(1, math.ceil(costCount * healRatio))
						repairCostMap[resId] = (repairCostMap[resId] or 0) + amt
					end
				end
				local tierCfg = BuildingConfig.Tiers[targetPiece.Tier]
				if tierCfg ~= nil and tierCfg.UpgradeCost ~= nil then
					for resId, costCount in tierCfg.UpgradeCost do
						if UPKEEP_ALLOWED_SET[resId] then
							local amt = math.max(1, math.ceil(costCount * healRatio))
							repairCostMap[resId] = (repairCostMap[resId] or 0) + amt
						end
					end
				end
				if next(repairCostMap) == nil then
					local resByTier = Config.Upkeep.ResourceByBuildTier :: { [string]: string }
					local fallbackRes = resByTier[targetPiece.Tier] or "metal_ore"
					repairCostMap[fallbackRes] = math.max(1, math.ceil(10 * healRatio))
				end

				if not BaseUpkeep.ConsumeCostFromTcStorage(tcPiece, repairCostMap) then
					sendBuildFeedback(
						player,
						false,
						"Недостаточно ресурсов в шкафу (TC) для ремонта",
						data.Base.BaseTier
					)
					return
				end
			end

			lastBuildActionTime[player] = now
			targetPiece.Hp = math.min(maxHp, targetPiece.Hp + actualHeal)
			record.Model:SetAttribute("Health", targetPiece.Hp)
			record.Model:SetAttribute("Hp", targetPiece.Hp)
			DefenseService.UpdateDefenseHp(uid, targetPiece.Hp, maxHp)
			BuildingGeometry.ApplyWearVisuals(
				record.Model,
				targetPiece.PieceType,
				targetPiece.Tier,
				targetPiece.Hp,
				maxHp
			)
			syncBaseState(player)
			if tcPiece ~= nil then
				syncToolCupboardForPlayer(player)
			end
			sendBuildFeedback(
				player,
				true,
				string.format("%s: +%d HP (%d/%d)", pieceConfig.Name, actualHeal, targetPiece.Hp, maxHp),
				data.Base.BaseTier
			)
			return
		end

		if not isCreative then
			local missingRatio = math.clamp((maxHp - targetPiece.Hp) / math.max(1, maxHp), 0.05, 1.0)
			local repairCostMap: { [string]: number } = {}
			for resId, costCount in pieceConfig.Cost do
				local amt = math.max(1, math.ceil(costCount * missingRatio * 0.5))
				repairCostMap[resId] = (repairCostMap[resId] or 0) + amt
			end
			local tierCfg = BuildingConfig.Tiers[targetPiece.Tier]
			if tierCfg ~= nil and tierCfg.UpgradeCost ~= nil then
				for resId, costCount in tierCfg.UpgradeCost do
					local amt = math.max(1, math.ceil(costCount * missingRatio * 0.5))
					repairCostMap[resId] = (repairCostMap[resId] or 0) + amt
				end
			end

			if not InventoryService.RemoveItems(player, costMapToBatch(repairCostMap)) then
				sendBuildFeedback(
					player,
					false,
					"Недостаточно ресурсов для ремонта",
					data.Base.BaseTier
				)
				return
			end
		end

		lastBuildActionTime[player] = now
		targetPiece.Hp = maxHp
		record.Model:SetAttribute("Health", maxHp)
		record.Model:SetAttribute("Hp", maxHp)
		DefenseService.UpdateDefenseHp(uid, maxHp, maxHp)
		BuildingGeometry.ApplyWearVisuals(record.Model, targetPiece.PieceType, targetPiece.Tier, maxHp, maxHp)
		syncBaseState(player)
		sendBuildFeedback(
			player,
			true,
			string.format("%s отремонтирован (%d HP)", pieceConfig.Name, maxHp),
			data.Base.BaseTier
		)
	end)
end

RepairRemote.OnBuildRepairRequest = onBuildRepairRequest

return RepairRemote
