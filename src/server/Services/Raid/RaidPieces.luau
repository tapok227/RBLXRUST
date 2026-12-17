--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Defenses = require(ReplicatedStorage.Shared.configs.Defenses)
local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local BuildingValidator = require(ServerScriptService.Server.Services.BuildingValidator)
local DefenseService = require(ServerScriptService.Server.Services.DefenseService)
local LootService = require(ServerScriptService.Server.Services.LootService)
local RaidExplosives = require(ServerScriptService.Server.Services.Raid.RaidExplosives)
local RaidOutpost = require(ServerScriptService.Server.Services.Raid.RaidOutpost)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local RaidState = require(ServerScriptService.Server.Services.Raid.RaidState)
local RaidDefender = require(ServerScriptService.Server.Services.Raid.RaidDefender)
local RaidStash = require(ServerScriptService.Server.Services.Raid.RaidStash)

type Slot = Types.Slot
type SavedBuildPiece = Types.SavedBuildPiece
type BaseData = Types.BaseData
type RaidPieceRecord = RaidState.RaidPieceRecord
type RaidSession = RaidState.RaidSession

local hasAnySlots = RaidState.HasAnySlots
local getOrCreateFolder = RaidState.GetOrCreateFolder
local storageMapToInventory = RaidState.StorageMapToInventory
local closestPointOnModel = RaidState.ClosestPointOnModel
local isCharacterInvulnerable = RaidState.IsCharacterInvulnerable
local RAID_STRUCTURES_FOLDER_NAME = RaidState.RAID_STRUCTURES_FOLDER_NAME
local LOOT_CONTAINERS_FOLDER_NAME = RaidState.LOOT_CONTAINERS_FOLDER_NAME
local activeSessions = RaidState.ActiveSessions

local triggerActiveRaidAlarm = RaidDefender.TriggerActiveRaidAlarm

local markTcCaptured = RaidStash.MarkTcCaptured
local startTcHack = RaidStash.StartTcHack
local notifyRaiderDamaged = RaidStash.NotifyRaiderDamaged

local RaidPieces = {}

local function createRaidPieceModel(piece: SavedBuildPiece, origin: Vector3): (Model, number)
	local canonicalType = BuildingGeometry.CanonicalPieceType(piece.PieceType)
	piece.PieceType = canonicalType
	local worldCF = BuildingGeometry.GetPieceWorldCFrame(piece, origin)
	local modelName = string.format("Raid_%s_%s", canonicalType, string.sub(piece.Uid, 1, 12))
	local model = BuildingGeometry.CreateModel(canonicalType, worldCF, false, modelName, piece.MountSurface)
	BuildingGeometry.ApplyTierVisuals(model, canonicalType, piece.Tier)

	local maxHp = BuildingGeometry.ComputeMaxHp(canonicalType, piece.Tier)
	BuildingGeometry.ApplyWearVisuals(model, canonicalType, piece.Tier, piece.Hp, maxHp)

	model:SetAttribute("RaidPieceUid", piece.Uid)
	model:SetAttribute("BuildUid", piece.Uid)
	model:SetAttribute("PieceType", canonicalType)
	model:SetAttribute("Tier", piece.Tier)
	if piece.MountSurface ~= nil then
		model:SetAttribute("MountSurface", piece.MountSurface)
	end
	model:SetAttribute("Health", piece.Hp)
	model:SetAttribute("Hp", piece.Hp)
	model:SetAttribute("MaxHealth", maxHp)
	model:SetAttribute("MaxHp", maxHp)
	model:SetAttribute("LastDamagedAt", piece.LastDamagedAt or 0)
	model:SetAttribute("IsRaidTarget", true)

	return model, maxHp
end

local function updatePieceDamageBillboard(record: RaidPieceRecord)
	local primary = record.Model.PrimaryPart
	if not primary then
		return
	end

	local existingGui = primary:FindFirstChild("DamageHpGui")
	local label: TextLabel? = nil

	if existingGui and existingGui:IsA("BillboardGui") then
		local found = existingGui:FindFirstChild("HpLabel")
		if found and found:IsA("TextLabel") then
			label = found
		end
	else
		local gui = Instance.new("BillboardGui")
		gui.Name = "DamageHpGui"
		gui.Size = UDim2.fromOffset(110, 26)
		gui.StudsOffset = Vector3.new(0, 2.5, 0)
		gui.AlwaysOnTop = true
		gui.MaxDistance = 45
		gui.Adornee = primary
		gui.Parent = primary

		local textLabel = Instance.new("TextLabel")
		textLabel.Name = "HpLabel"
		textLabel.Size = UDim2.fromScale(1, 1)
		textLabel.BackgroundColor3 = Color3.fromRGB(22, 16, 16)
		textLabel.BackgroundTransparency = 0.25
		textLabel.BorderSizePixel = 0
		textLabel.Font = Enum.Font.GothamBold
		textLabel.TextSize = 12
		textLabel.TextColor3 = Color3.fromRGB(255, 195, 130)
		textLabel.Parent = gui

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 4)
		corner.Parent = textLabel

		label = textLabel
	end

	if label then
		label.Text = string.format("%d / %d HP", math.max(0, math.floor(record.Piece.Hp)), record.MaxHp)
	end
end

local function destroyRaidPiece(session: RaidSession, uid: string, dropStorageLoot: boolean)
	local record = session.Pieces[uid]
	if record == nil then
		return
	end
	session.Pieces[uid] = nil
	DefenseService.UnregisterDefense(uid)

	local dropPos = if record.Model.PrimaryPart then record.Model.PrimaryPart.Position else session.Origin
	local canonical = BuildingGeometry.CanonicalPieceType(record.Piece.PieceType)

	if record.ContainerId ~= nil then
		local state = if dropStorageLoot then LootService.GetContainerState(record.ContainerId) else nil
		LootService.UnregisterContainer(record.ContainerId)
		if state ~= nil and hasAnySlots(state.Slots, Types.INVENTORY_SIZE) then
			RaidOutpost.SpawnDroppedLootBag(
				session,
				dropPos,
				state.Slots,
				getOrCreateFolder(LOOT_CONTAINERS_FOLDER_NAME)
			)
		end
	elseif dropStorageLoot and record.Piece.Storage ~= nil then
		local fallbackSlots = storageMapToInventory(record.Piece.Storage, Config.Upkeep.TcStorageSlots)
		if hasAnySlots(fallbackSlots, Config.Upkeep.TcStorageSlots) then
			RaidOutpost.SpawnDroppedLootBag(
				session,
				dropPos,
				fallbackSlots,
				getOrCreateFolder(LOOT_CONTAINERS_FOLDER_NAME)
			)
		end
	end

	if record.Model.Parent then
		record.Model:Destroy()
	end

	if dropStorageLoot and canonical == "tool_cupboard" and not session.TcCaptured then
		markTcCaptured(session, "Enemy TC Destroyed — Extract Available")
	end
end

local function damageRaidPiece(
	uid: string,
	rawDamage: number,
	damageKind: string,
	_attacker: Player?
): (boolean, boolean)
	if not SecurityService.IsFiniteNumber(rawDamage) or rawDamage <= 0 then
		return false, false
	end

	for _, session in activeSessions do
		local record = session.Pieces[uid]
		if record ~= nil and record.Model.Parent ~= nil then
			if not session.AlarmTriggered and not session.IsSelfRaid and session.TargetUserId > 0 then
				triggerActiveRaidAlarm(session)
			end
			local tierCfg = BuildingConfig.Tiers[record.Piece.Tier] or BuildingConfig.Tiers.wood
			local finalDamage: number
			if damageKind == "Explosion" then
				finalDamage = BuildingConfig.ComputeExplosionDamage(
					rawDamage,
					record.Piece.PieceType,
					record.Piece.Tier,
					record.Model:GetAttribute("HasDoor") == true
				)
			else
				finalDamage = math.max(1, math.floor(rawDamage * tierCfg.ToolDamageMultiplier + 0.5))
			end
			local nowClock = os.clock()
			record.Piece.Hp -= finalDamage
			record.Piece.LastDamagedAt = nowClock
			record.Model:SetAttribute("LastDamagedAt", nowClock)
			record.Model:SetAttribute("LastDamagedServerTime", Workspace:GetServerTimeNow())
			if record.Piece.Hp <= 0 then
				destroyRaidPiece(session, uid, true)
				local remainingPieces: { SavedBuildPiece } = {}
				for _, rec in session.Pieces do
					table.insert(remainingPieces, rec.Piece)
				end
				for _, unsupportedUid in BuildingValidator.FindUnsupportedPieces(remainingPieces, nil) do
					if session.Pieces[unsupportedUid] ~= nil then
						destroyRaidPiece(session, unsupportedUid, true)
					end
				end
				return true, true
			else
				record.Model:SetAttribute("Health", record.Piece.Hp)
				record.Model:SetAttribute("Hp", record.Piece.Hp)
				DefenseService.UpdateDefenseHp(uid, record.Piece.Hp, nil)
				BuildingGeometry.ApplyWearVisuals(
					record.Model,
					record.Piece.PieceType,
					record.Piece.Tier,
					record.Piece.Hp,
					record.MaxHp
				)
				updatePieceDamageBillboard(record)
				return true, false
			end
		end
	end

	return false, false
end

local function spawnRaidTargetBase(session: RaidSession, baseData: BaseData)
	local folder = getOrCreateFolder(RAID_STRUCTURES_FOLDER_NAME)
	local foundTcUid: string? = nil

	for _, savedPiece in baseData.Pieces do
		local pieceConfig = BuildingConfig.Pieces[savedPiece.PieceType]
		if pieceConfig == nil then
			continue
		end

		local copiedStorage: { [string]: Slot }? = nil
		if type(savedPiece.Storage) == "table" then
			copiedStorage = {}
			for k, s in savedPiece.Storage do
				if type(s) == "table" and type(s.Id) == "string" and type(s.Count) == "number" then
					(copiedStorage :: { [string]: Slot })[k] = { Id = s.Id, Count = s.Count }
				end
			end
		end

		local pieceCopy: SavedBuildPiece = {
			Uid = savedPiece.Uid,
			PieceType = savedPiece.PieceType,
			Tier = savedPiece.Tier,
			PosX = savedPiece.PosX,
			PosY = savedPiece.PosY,
			PosZ = savedPiece.PosZ,
			RotY = savedPiece.RotY,
			AnchorUid = savedPiece.AnchorUid,
			SocketId = savedPiece.SocketId,
			MountSurface = savedPiece.MountSurface,
			Hp = savedPiece.Hp,
			Storage = copiedStorage,
			GridX = savedPiece.GridX,
			GridY = savedPiece.GridY,
			GridZ = savedPiece.GridZ,
		}

		local model, maxHp = createRaidPieceModel(pieceCopy, session.Origin)
		model.Parent = folder

		local canonical = BuildingGeometry.CanonicalPieceType(pieceCopy.PieceType)
		local containerId: string? = nil
		if canonical == "storage_box" then
			local storageSlots = pieceConfig.StorageSlots or 18
			local initialSlots = storageMapToInventory(pieceCopy.Storage, storageSlots)
			local containerTitle = string.format("%s's Chest", session.TargetName)
			local registeredId =
				LootService.RegisterStorageContainer(model, containerTitle, nil, storageSlots, initialSlots, nil, false)
			if #registeredId > 0 then
				containerId = registeredId
			end
		elseif canonical == "tool_cupboard" then
			foundTcUid = pieceCopy.Uid
			local primary = model.PrimaryPart
			if primary then
				local hackPrompt = Instance.new("ProximityPrompt")
				hackPrompt.Name = "TcHackPrompt"
				hackPrompt.ActionText = string.format("Hack / Capture TC (%ds)", Config.Raid.TcHackDuration)
				hackPrompt.ObjectText = string.format("%s's Tool Cupboard", session.TargetName)
				hackPrompt.HoldDuration = 0
				hackPrompt.MaxActivationDistance = Config.Raid.TcHackMaxDistance
				hackPrompt.RequiresLineOfSight = false
				hackPrompt.Parent = primary
				session.TcHackPrompt = hackPrompt
				session.Janitor:Add(hackPrompt.Triggered:Connect(function(triggerPlayer: Player)
					if triggerPlayer == session.Raider then
						startTcHack(session)
					end
				end))
			end
		elseif Defenses.Get(canonical) ~= nil then
			local worldCF = BuildingGeometry.GetPieceWorldCFrame(pieceCopy, session.Origin)
			DefenseService.RegisterDefense({
				Uid = pieceCopy.Uid,
				PieceType = canonical,
				Model = model,
				BaseWorldCF = worldCF,
				OwnerUserId = session.TargetUserId,
				IsRaidInstance = true,
				IsQaTest = false,
				InfiniteAmmo = session.IsSelfRaid,
				AllowOwnerTarget = session.IsSelfRaid,
				PieceRef = pieceCopy,
				Hp = pieceCopy.Hp,
				MaxHp = maxHp,
				OnSelfDamage = function(defUid: string, dmg: number)
					damageRaidPiece(defUid, dmg, "Tool", nil)
				end,
				OnSelfDestroy = function(defUid: string)
					destroyRaidPiece(session, defUid, false)
				end,
			})
		end

		session.Pieces[pieceCopy.Uid] = {
			Piece = pieceCopy,
			Model = model,
			ContainerId = containerId,
			MaxHp = maxHp,
		}
	end

	session.TcPieceUid = foundTcUid
	if foundTcUid == nil then
		session.TcCaptured = true
	end
end

local function getExplosionDeps(): RaidExplosives.ExplosionDeps
	return {
		ActiveSessions = activeSessions,
		ClosestPointOnModel = closestPointOnModel,
		DestroyRaidPiece = destroyRaidPiece,
		UpdatePieceDamageBillboard = updatePieceDamageBillboard,
		IsCharacterInvulnerable = isCharacterInvulnerable,
		NotifyRaiderDamaged = notifyRaiderDamaged,
	}
end

RaidPieces.CreateRaidPieceModel = createRaidPieceModel
RaidPieces.UpdatePieceDamageBillboard = updatePieceDamageBillboard
RaidPieces.DestroyRaidPiece = destroyRaidPiece
RaidPieces.DamageRaidPiece = damageRaidPiece
RaidPieces.SpawnRaidTargetBase = spawnRaidTargetBase
RaidPieces.GetExplosionDeps = getExplosionDeps

return RaidPieces
