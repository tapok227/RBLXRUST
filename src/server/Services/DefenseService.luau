--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local BuildingGeometry = require(ReplicatedStorage.Shared.BuildingGeometry)
local Defenses = require(ReplicatedStorage.Shared.configs.Defenses)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local DefenseState = require(ServerScriptService.Server.Services.Defense.DefenseState)
local DefenseTargeting = require(ServerScriptService.Server.Services.Defense.DefenseTargeting)
local Traps = require(ServerScriptService.Server.Services.Defense.Traps)
local Turrets = require(ServerScriptService.Server.Services.Defense.Turrets)

type Slot = Types.Slot
type SavedBuildPiece = Types.SavedBuildPiece
type ActiveDefenseRecord = DefenseState.ActiveDefenseRecord
export type RegisterDefenseOptions = DefenseState.RegisterDefenseOptions
export type RaidHookBindings = DefenseState.RaidHookBindings

local SCAN_INTERVAL = DefenseState.SCAN_INTERVAL
local MAX_AMMO_STACK = DefenseState.MAX_AMMO_STACK
local defensesByUid = DefenseState.DefensesByUid
local openDefenseByPlayer = DefenseState.OpenDefenseByPlayer
local raidHooks = DefenseState.RaidHooks
local getDefenseOriginPosition = DefenseState.GetDefenseOriginPosition
local consumeStorageAmmo = DefenseState.ConsumeStorageAmmo
local depositStorageAmmo = DefenseState.DepositStorageAmmo
local syncDefenseUiForOwner = DefenseState.SyncDefenseUiForOwner
local closeDefenseUiForPlayer = DefenseState.CloseDefenseUiForPlayer
local broadcastDefenseEffect = DefenseTargeting.BroadcastDefenseEffect
local setSensorColor = DefenseTargeting.SetSensorColor
local tickFloorSpikes = Traps.TickFloorSpikes
local tickLandmine = Traps.TickLandmine
local tickShotgunTrap = Traps.TickShotgunTrap
local tickAutoTurret = Turrets.TickAutoTurret
local tickHbhfSensor = Turrets.TickHbhfSensor
local tickSmartDoor = Turrets.TickSmartDoor
local setDoorIndicatorColor = Turrets.SetDoorIndicatorColor

local lastScanClock = 0
local isInitialized = false

local DefenseService = {}

local function onHeartbeat()
	local now = os.clock()
	if (now - lastScanClock) < SCAN_INTERVAL then
		return
	end
	lastScanClock = now

	local snapshot: { ActiveDefenseRecord } = {}
	for _, record in defensesByUid do
		if record.Model.Parent ~= nil then
			table.insert(snapshot, record)
		end
	end

	for _, record in snapshot do
		if record.Model.Parent == nil or defensesByUid[record.Uid] ~= record then
			continue
		end
		if record.PieceType == "floor_spikes" then
			tickFloorSpikes(record, now)
		elseif record.PieceType == "landmine" then
			tickLandmine(record)
		elseif record.PieceType == "shotgun_trap" then
			tickShotgunTrap(record, now)
		elseif record.PieceType == "auto_turret" then
			tickAutoTurret(record, now)
		elseif record.PieceType == "hbhf_sensor" then
			tickHbhfSensor(record, now)
		elseif record.PieceType == "smart_door" then
			tickSmartDoor(record, now)
		end
	end
end

local function attachAmmoPrompt(record: ActiveDefenseRecord)
	if record.IsRaidInstance or record.IsQaTest then
		return
	end
	if record.Config.AmmoId == nil or (record.Config.AmmoSlots or 0) <= 0 then
		return
	end
	local primary = record.Model.PrimaryPart
	if primary == nil then
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DefenseAmmoPrompt"
	prompt.ActionText = "Manage Ammo"
	prompt.ObjectText = record.Config.Name
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = primary

	record.Prompt = prompt
	record.PromptConn = prompt.Triggered:Connect(function(triggerPlayer: Player)
		if triggerPlayer.UserId ~= record.OwnerUserId then
			return
		end
		if not SecurityService.IsWithinDistance(triggerPlayer, primary.Position, Types.MAX_LOOT_DISTANCE) then
			return
		end
		openDefenseByPlayer[triggerPlayer] = record.Uid
		syncDefenseUiForOwner(record)
	end)
end

local function onDefenseAction(player: Player, actionAny: any, argAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.DefenseAction) then
		return
	end
	if DataService.IsTeleporting(player) or SecurityService.IsTransactionLocked(player) then
		return
	end
	if not SecurityService.IsValidString(actionAny, 1, 32) then
		return
	end

	local action = actionAny :: string
	if action == "Close" then
		openDefenseByPlayer[player] = nil
		return
	end

	local openUid = openDefenseByPlayer[player]
	if openUid == nil then
		return
	end

	SecurityService.RunLocked(player, "DefenseAction", function()
		local record = defensesByUid[openUid]
		if record == nil or record.Model.Parent == nil or record.OwnerUserId ~= player.UserId then
			closeDefenseUiForPlayer(player)
			return
		end

		local originPos = getDefenseOriginPosition(record)
		if not SecurityService.IsWithinDistance(player, originPos, Types.MAX_LOOT_DISTANCE) then
			closeDefenseUiForPlayer(player)
			return
		end

		local ammoId = record.Config.AmmoId
		local maxSlots = record.Config.AmmoSlots or 0
		if ammoId == nil or maxSlots <= 0 then
			closeDefenseUiForPlayer(player)
			return
		end

		if action == "DepositAmmo" then
			if CreativeService.IsCreative(player) then
				depositStorageAmmo(record, MAX_AMMO_STACK)
				syncDefenseUiForOwner(record)
				return
			end
			local owned = InventoryService.GetItemCount(player, ammoId)
			if owned <= 0 then
				syncDefenseUiForOwner(record)
				return
			end
			local toDeposit = math.min(owned, MAX_AMMO_STACK)
			local added = depositStorageAmmo(record, toDeposit)
			if added > 0 then
				if not InventoryService.RemoveItem(player, ammoId, added) then
					consumeStorageAmmo(record, added)
				end
			end
			syncDefenseUiForOwner(record)
		elseif action == "WithdrawSlot" then
			if not SecurityService.IsValidInteger(argAny, 1, maxSlots) then
				return
			end
			local slotIdx = argAny :: number
			local key = tostring(slotIdx)
			local slot = record.Storage[key]
			if slot ~= nil and slot.Count > 0 then
				local added = InventoryService.AddItem(player, slot.Id, slot.Count)
				if added > 0 then
					slot.Count -= added
					if slot.Count <= 0 then
						record.Storage[key] = nil
					end
					if record.PieceRef ~= nil then
						record.PieceRef.Storage = record.Storage
					end
					if record.OnStorageChanged ~= nil then
						record.OnStorageChanged(record.Uid)
					end
				end
			end
			syncDefenseUiForOwner(record)
		end
	end)
end

local function tryApplyQaRepairWear(inst: Instance)
	if not inst:IsA("Model") or inst:GetAttribute("IsQaRepairTarget") ~= true then
		return
	end
	local pieceTypeAttr = inst:GetAttribute("PieceType")
	local tierAttr = inst:GetAttribute("Tier")
	local hpAttr = inst:GetAttribute("Health") or inst:GetAttribute("Hp")
	local maxHpAttr = inst:GetAttribute("MaxHealth") or inst:GetAttribute("MaxHp")
	if
		typeof(pieceTypeAttr) ~= "string"
		or typeof(tierAttr) ~= "string"
		or typeof(hpAttr) ~= "number"
		or typeof(maxHpAttr) ~= "number"
	then
		return
	end
	local canonical = BuildingGeometry.CanonicalPieceType(pieceTypeAttr)
	BuildingGeometry.ApplyWearVisuals(inst, canonical, tierAttr :: Types.BuildTier, hpAttr, maxHpAttr)
end

local function tryRegisterQaModel(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	tryApplyQaRepairWear(inst)
	if inst:GetAttribute("IsQaDefense") ~= true then
		return
	end
	local pieceTypeAttr = inst:GetAttribute("PieceType")
	if typeof(pieceTypeAttr) ~= "string" then
		return
	end
	local canonical = BuildingGeometry.CanonicalPieceType(pieceTypeAttr)
	local defCfg = Defenses.Get(canonical)
	if defCfg == nil then
		return
	end

	local uidAttr = inst:GetAttribute("DefenseUid")
	local uid = if typeof(uidAttr) == "string" and #uidAttr > 0 then uidAttr else inst:GetFullName()
	if defensesByUid[uid] ~= nil then
		return
	end

	local initAmmoAttr = inst:GetAttribute("InitialAmmo")
	local initAmmo = if typeof(initAmmoAttr) == "number" and initAmmoAttr > 0 then math.floor(initAmmoAttr) else 30
	local storage: { [string]: Slot } = {}
	if defCfg.AmmoId ~= nil and (defCfg.AmmoSlots or 0) > 0 and initAmmo > 0 then
		storage["1"] = { Id = defCfg.AmmoId, Count = math.min(initAmmo, MAX_AMMO_STACK) }
	end

	local maxHpAttr = inst:GetAttribute("MaxHealth")
	local maxHp = if typeof(maxHpAttr) == "number" and maxHpAttr > 0 then maxHpAttr else defCfg.BaseHp
	local hpAttr = inst:GetAttribute("Health")
	local hp = if typeof(hpAttr) == "number" and hpAttr > 0 then hpAttr else maxHp
	if hp < maxHp then
		BuildingGeometry.ApplyWearVisuals(inst, canonical, "wood", hp, maxHp)
	end

	local mountAttr = inst:GetAttribute("MountSurface")
	local mountSurface: Types.DefenseMountSurface? = if mountAttr == "Floor"
			or mountAttr == "Wall"
			or mountAttr == "Ceiling"
		then mountAttr :: Types.DefenseMountSurface
		else nil

	local baseCF = inst:GetPivot()
	local dummyPiece: SavedBuildPiece = {
		Uid = uid,
		PieceType = canonical,
		Tier = "wood",
		PosX = baseCF.Position.X,
		PosY = baseCF.Position.Y,
		PosZ = baseCF.Position.Z,
		RotY = BuildingGeometry.ExtractYawDegrees(baseCF),
		MountSurface = mountSurface,
		Hp = hp,
		Storage = storage,
	}

	DefenseService.RegisterDefense({
		Uid = uid,
		PieceType = canonical,
		Model = inst,
		BaseWorldCF = baseCF,
		OwnerUserId = 0,
		IsRaidInstance = false,
		IsQaTest = true,
		PieceRef = dummyPiece,
		Hp = hp,
		MaxHp = maxHp,
		OnSelfDamage = function(defUid: string, dmg: number)
			local rec = defensesByUid[defUid]
			if rec == nil then
				return
			end
			rec.Hp -= dmg
			rec.Model:SetAttribute("Health", math.max(0, rec.Hp))
			rec.Model:SetAttribute("Hp", math.max(0, rec.Hp))
			if rec.Hp <= 0 then
				DefenseService.UnregisterDefense(defUid)
				if rec.Model.Parent ~= nil then
					rec.Model:Destroy()
				end
			end
		end,
		OnSelfDestroy = function(defUid: string)
			local rec = defensesByUid[defUid]
			DefenseService.UnregisterDefense(defUid)
			if rec ~= nil and rec.Model.Parent ~= nil then
				rec.Model:Destroy()
			end
		end,
	})
end

local function scanQaTestArena()
	local qaFolder = Workspace:FindFirstChild("QA_TestArena")
	if qaFolder == nil then
		return
	end
	for _, desc in qaFolder:GetDescendants() do
		tryRegisterQaModel(desc)
	end
	qaFolder.DescendantAdded:Connect(function(desc: Instance)
		task.defer(tryRegisterQaModel, desc)
	end)
end

function DefenseService.BindRaidHooks(hooks: RaidHookBindings)
	-- Мутируем таблицу на месте: подмодули держат ссылку DefenseState.RaidHooks.
	raidHooks.TriggerExplosion = hooks.TriggerExplosion
	raidHooks.NotifyRaiderDamaged = hooks.NotifyRaiderDamaged
end

function DefenseService.RegisterDefense(options: RegisterDefenseOptions)
	local canonical = BuildingGeometry.CanonicalPieceType(options.PieceType)
	local defCfg = Defenses.Get(canonical)
	if defCfg == nil then
		return
	end

	DefenseService.UnregisterDefense(options.Uid)

	local storage: { [string]: Slot }
	if options.PieceRef ~= nil then
		options.PieceRef.Storage = options.PieceRef.Storage or {}
		storage = options.PieceRef.Storage :: { [string]: Slot }
	else
		storage = {}
	end

	local record: ActiveDefenseRecord = {
		Uid = options.Uid,
		PieceType = canonical,
		Config = defCfg,
		Model = options.Model,
		BaseWorldCF = options.BaseWorldCF or options.Model:GetPivot(),
		OwnerUserId = options.OwnerUserId,
		OwnerPlayer = options.OwnerPlayer,
		IsRaidInstance = options.IsRaidInstance == true,
		IsQaTest = options.IsQaTest == true,
		InfiniteAmmo = options.InfiniteAmmo == true,
		AllowOwnerTarget = options.AllowOwnerTarget == true,
		PieceRef = options.PieceRef,
		Storage = storage,
		Hp = options.Hp or defCfg.BaseHp,
		MaxHp = options.MaxHp or defCfg.BaseHp,
		LastFireTime = 0,
		DisabledUntil = 0,
		OpenUntil = 0,
		IsDoorOpen = options.Model:GetAttribute("DoorOpen") == true,
		Triggered = false,
		LockTarget = nil,
		LockStartTime = 0,
		LastLockEffectTime = 0,
		BurstRemaining = 0,
		NextBurstShotTime = 0,
		Prompt = nil,
		PromptConn = nil,
		OnSelfDamage = options.OnSelfDamage,
		OnSelfDestroy = options.OnSelfDestroy,
		OnStorageChanged = options.OnStorageChanged,
	}

	defensesByUid[options.Uid] = record
	attachAmmoPrompt(record)
end

function DefenseService.UnregisterDefense(uid: string)
	local record = defensesByUid[uid]
	if record == nil then
		return
	end
	defensesByUid[uid] = nil

	if record.PromptConn ~= nil then
		record.PromptConn:Disconnect()
		record.PromptConn = nil
	end
	if record.Prompt ~= nil then
		record.Prompt:Destroy()
		record.Prompt = nil
	end

	for plr, openUid in openDefenseByPlayer do
		if openUid == uid then
			closeDefenseUiForPlayer(plr)
		end
	end
end

function DefenseService.UpdateDefenseHp(uid: string, hp: number, maxHp: number?)
	local record = defensesByUid[uid]
	if record == nil then
		return
	end
	record.Hp = hp
	if maxHp ~= nil and maxHp > 0 then
		record.MaxHp = maxHp
	end
	syncDefenseUiForOwner(record)
end

function DefenseService.GetActiveCount(): number
	local count = 0
	for _ in defensesByUid do
		count += 1
	end
	return count
end

function DefenseService.DisableTurretsInRadius(origin: Vector3, radius: number, duration: number): number
	local now = os.clock()
	local untilTime = now + math.max(0.1, duration)
	local affected = 0
	for _, record in defensesByUid do
		local isEmpAffected = record.PieceType == "auto_turret"
			or record.PieceType == "hbhf_sensor"
			or record.PieceType == "smart_door"
		if record.Model.Parent == nil or not isEmpAffected then
			continue
		end
		local pos = getDefenseOriginPosition(record)
		if (pos - origin).Magnitude <= radius then
			if untilTime > record.DisabledUntil then
				record.DisabledUntil = untilTime
			end
			record.LockTarget = nil
			record.BurstRemaining = 0
			record.Model:SetAttribute("DisabledUntil", record.DisabledUntil)
			record.Model:SetAttribute("EmpDisabled", true)
			if record.PieceType == "smart_door" then
				setDoorIndicatorColor(record.Model, Color3.fromRGB(60, 185, 255))
			else
				setSensorColor(record, Color3.fromRGB(60, 185, 255))
			end
			broadcastDefenseEffect("TurretEmp", pos, {})
			affected += 1
		end
	end
	return affected
end

function DefenseService.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	Net.InitServer()

	Net.GetEvent(Net.Events.DefenseAction).OnServerEvent:Connect(onDefenseAction)

	Players.PlayerRemoving:Connect(function(player: Player)
		openDefenseByPlayer[player] = nil
	end)

	scanQaTestArena()
	Workspace.ChildAdded:Connect(function(child: Instance)
		if child.Name == "QA_TestArena" then
			task.defer(scanQaTestArena)
		end
	end)

	RunService.Heartbeat:Connect(onHeartbeat)
end

return DefenseService
