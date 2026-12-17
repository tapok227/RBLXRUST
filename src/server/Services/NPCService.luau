--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local NPCs = require(ReplicatedStorage.Shared.configs.NPCs)
local Janitor = require(ReplicatedStorage.Shared.Janitor)
local Net = require(ReplicatedStorage.Shared.Net)
local LootService = require(ServerScriptService.Server.Services.LootService)
local NpcCommon = require(ServerScriptService.Server.Services.NPC.NpcCommon)
local NpcModels = require(ServerScriptService.Server.Services.NPC.NpcModels)
local NpcCombat = require(ServerScriptService.Server.Services.NPC.NpcCombat)
local NpcBrain = require(ServerScriptService.Server.Services.NPC.NpcBrain)

type NPCConfig = Types.NPCConfig
type SpawnMarkerRecord = NpcCommon.SpawnMarkerRecord
type ActiveNpcRecord = NpcCommon.ActiveNpcRecord

local AI_TICK_INTERVAL = NpcCommon.AI_TICK_INTERVAL
local FLEE_DURATION = NpcCommon.FLEE_DURATION
local rng = NpcCommon.Rng
local isMainMapPlace = NpcCommon.IsMainMapPlace
local getOrCreateFolder = NpcCommon.GetOrCreateFolder
local hasAnyLootSlots = NpcCommon.HasAnyLootSlots
local getAlivePlayerParts = NpcCommon.GetAlivePlayerParts
local raycastGroundY = NpcCommon.RaycastGroundY
local buildEnvironmentExcludeList = NpcCommon.BuildEnvironmentExcludeList
local buildGuardModel = NpcModels.BuildGuardModel
local buildAnimalModel = NpcModels.BuildAnimalModel
local updateHpBar = NpcCombat.UpdateHpBar
local stepRangedGuard = NpcBrain.StepRangedGuard
local stepMeleeAnimal = NpcBrain.StepMeleeAnimal
local stepPassiveAnimal = NpcBrain.StepPassiveAnimal

local nextNpcSeq = 0
local nextBagSeq = 0

local markerRecordsByPart: { [BasePart]: SpawnMarkerRecord } = {}
local activeNpcs: { [string]: ActiveNpcRecord } = {}
local activeNpcCount = 0
local serverHasPlayers = false
local aiLoopThread: thread? = nil
local isInitialized = false

local NPCService = {}

local function spawnNpcLootBag(cfg: NPCConfig, deathPosition: Vector3)
	local slots = LootService.RollLootTable(cfg.LootTableId)
	if not hasAnyLootSlots(slots) then
		return
	end

	local lootFolder = getOrCreateFolder("LootContainers")
	local exclude = buildEnvironmentExcludeList()
	local groundY = raycastGroundY(deathPosition.X, deathPosition.Y, deathPosition.Z, exclude)
	local dropPos = Vector3.new(deathPosition.X, (groundY or deathPosition.Y) + 0.6, deathPosition.Z)

	nextBagSeq += 1
	local model = Instance.new("Model")
	model.Name = string.format("NPCLootBag_%d", nextBagSeq)

	local bodyColor = if cfg.Kind == "Guard" then Color3.fromRGB(70, 82, 66) else Color3.fromRGB(115, 78, 52)
	local tieColor = if cfg.Kind == "Guard" then Color3.fromRGB(190, 165, 85) else Color3.fromRGB(165, 130, 90)

	local body = Instance.new("Part")
	body.Name = "BagBody"
	body.Size = Vector3.new(2.0, 1.2, 1.5)
	body.CFrame = CFrame.new(dropPos)
	body.Anchored = true
	body.CanCollide = false
	body.Color = bodyColor
	body.Material = Enum.Material.Fabric
	body.Parent = model

	local top = Instance.new("Part")
	top.Name = "BagTop"
	top.Size = Vector3.new(1.5, 0.35, 1.2)
	top.CFrame = CFrame.new(dropPos + Vector3.new(0, 0.65, 0))
	top.Anchored = true
	top.CanCollide = false
	top.Color = tieColor
	top.Material = Enum.Material.Fabric
	top.Parent = model

	model.PrimaryPart = body

	local title = string.format("%s Loot", cfg.DisplayName)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LootPrompt"
	prompt.ActionText = if cfg.Kind == "Animal" then "Harvest" else "Loot Body"
	prompt.ObjectText = title
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = body

	model.Parent = lootFolder
	LootService.RegisterSlotsContainer(model, title, cfg.DisplayName, slots, Types.LOOT_CONTAINER_LIFETIME)
end

local function cleanupActiveNpc(record: ActiveNpcRecord)
	if activeNpcs[record.Id] == record then
		activeNpcs[record.Id] = nil
		activeNpcCount = math.max(0, activeNpcCount - 1)
	end
	if record.Marker.ActiveNpc == record then
		record.Marker.ActiveNpc = nil
	end
	record.Alive = false
	record.BurstActive = false
	if record.ActiveBurstThread ~= nil then
		if coroutine.status(record.ActiveBurstThread) == "suspended" then
			task.cancel(record.ActiveBurstThread)
		end
		record.ActiveBurstThread = nil
	end
	record.Janitor:Destroy()
end

local function scheduleMarkerRespawn(marker: SpawnMarkerRecord)
	if marker.Destroyed or not serverHasPlayers then
		return
	end
	if marker.RespawnThread ~= nil then
		return
	end
	local delaySec = math.max(5, marker.RespawnTime)
	marker.RespawnThread = task.delay(delaySec, function()
		marker.RespawnThread = nil
		if not marker.Destroyed and serverHasPlayers and marker.ActiveNpc == nil then
			NPCService.SpawnFromMarker(marker.Part)
		end
	end)
end

local function spawnNpcInternal(marker: SpawnMarkerRecord): Model?
	if marker.Destroyed or marker.ActiveNpc ~= nil then
		return nil
	end

	local cfg = marker.Config
	local activeFolder = getOrCreateFolder("ActiveNPCs")
	local exclude = buildEnvironmentExcludeList()
	local rawPos = marker.Part.Position
	local groundY = raycastGroundY(rawPos.X, rawPos.Y, rawPos.Z, exclude)
	local spawnPos = Vector3.new(rawPos.X, groundY or rawPos.Y, rawPos.Z)
	marker.SpawnPosition = spawnPos

	nextNpcSeq += 1
	local npcId = string.format("%s_%d", cfg.Id, nextNpcSeq)

	local model: Model
	local humanoid: Humanoid
	local hrp: BasePart
	local head: BasePart
	local muzzle: BasePart? = nil
	local billboard: BillboardGui
	local hpFill: Frame
	local hpLabel: TextLabel

	if cfg.Kind == "Guard" then
		model, humanoid, hrp, head, muzzle, billboard, hpFill, hpLabel = buildGuardModel(npcId, cfg, spawnPos)
	else
		model, humanoid, hrp, head, billboard, hpFill, hpLabel = buildAnimalModel(npcId, cfg, spawnPos)
	end

	local janitor = Janitor.new()
	janitor:Add(model)

	local record: ActiveNpcRecord = {
		Id = npcId,
		Marker = marker,
		Config = cfg,
		Model = model,
		Humanoid = humanoid,
		RootPart = hrp,
		Head = head,
		Muzzle = muzzle,
		Janitor = janitor,
		State = "Patrol",
		TargetPlayer = nil,
		ThreatPosition = nil,
		LastSeenTime = 0,
		AlertUntil = 0,
		StateUntil = 0,
		NextMoveTime = 0,
		NextAttackTime = 0,
		ReturnStartedAt = 0,
		StrafeSign = if rng:NextNumber() < 0.5 then -1 else 1,
		BurstActive = false,
		ActiveBurstThread = nil,
		AmmoInMag = cfg.MagazineSize or 9,
		ReloadingUntil = 0,
		LastStuckCheckTime = os.clock(),
		LastStuckPos = spawnPos,
		AvoidanceUntil = 0,
		AvoidanceGoal = nil,
		Alive = true,
		PrevHealth = cfg.MaxHealth,
		HpFill = hpFill,
		HpLabel = hpLabel,
		HpBillboard = billboard,
	}

	janitor:Add(humanoid.HealthChanged:Connect(function(newHp: number)
		if not record.Alive then
			return
		end
		updateHpBar(record, newHp)
		local tookDamage = newHp < record.PrevHealth
		record.PrevHealth = newHp

		if tookDamage and newHp > 0 then
			local attackerUid = model:GetAttribute("LastAttackerUserId")
			if typeof(attackerUid) == "number" then
				local attacker = Players:GetPlayerByUserId(attackerUid)
				if attacker ~= nil then
					local _, attackerHrp = getAlivePlayerParts(attacker)
					if attackerHrp ~= nil then
						local dist = (attackerHrp.Position - hrp.Position).Magnitude
						if dist <= cfg.ChaseRadius * 1.4 then
							if cfg.Behavior == "RangedHostile" then
								record.TargetPlayer = attacker
								record.LastSeenTime = os.clock()
								if record.State == "Patrol" or record.State == "Return" or record.State == "Alert" then
									record.State = "Combat"
								end
							elseif cfg.Behavior == "MeleeHostile" then
								record.TargetPlayer = attacker
								record.LastSeenTime = os.clock()
								record.State = "Chase"
							else
								record.ThreatPosition = attackerHrp.Position
								record.State = "Flee"
								record.StateUntil = os.clock() + FLEE_DURATION
							end
						end
					end
				end
			end
		end
	end))

	janitor:Add(humanoid.Died:Connect(function()
		if not record.Alive then
			return
		end
		record.Alive = false
		local deathPos = hrp.Position
		updateHpBar(record, 0)
		spawnNpcLootBag(cfg, deathPos)

		task.delay(0.35, function()
			cleanupActiveNpc(record)
			scheduleMarkerRespawn(marker)
		end)
	end))

	janitor:Add(model.AncestryChanged:Connect(function(_, parent)
		if parent == nil and record.Alive then
			cleanupActiveNpc(record)
		end
	end))

	model.Parent = activeFolder
	pcall(function()
		hrp:SetNetworkOwner(nil)
	end)

	marker.ActiveNpc = record
	activeNpcs[npcId] = record
	activeNpcCount += 1

	return model
end

local function stepAiTick()
	if not isMainMapPlace() then
		return
	end
	local now = os.clock()
	local exclude = buildEnvironmentExcludeList()

	local snapshot: { ActiveNpcRecord } = {}
	for _, record in activeNpcs do
		if record.Alive then
			table.insert(snapshot, record)
		end
	end

	for _, record in snapshot do
		if not record.Alive or record.Model.Parent == nil or record.Humanoid.Health <= 0 then
			continue
		end
		if record.Config.Behavior == "RangedHostile" then
			stepRangedGuard(record, now, exclude)
		elseif record.Config.Behavior == "MeleeHostile" then
			stepMeleeAnimal(record, now, exclude)
		else
			stepPassiveAnimal(record, now, exclude)
		end
	end
end

local function ensureAiLoopRunning()
	if aiLoopThread ~= nil or not serverHasPlayers then
		return
	end
	aiLoopThread = task.spawn(function()
		while serverHasPlayers do
			stepAiTick()
			task.wait(AI_TICK_INTERVAL)
		end
		aiLoopThread = nil
	end)
end

local function registerMarkerPart(inst: Instance)
	if not inst:IsA("BasePart") or markerRecordsByPart[inst] ~= nil then
		return
	end

	local npcTypeAttr = inst:GetAttribute("NPCType")
	if typeof(npcTypeAttr) ~= "string" then
		return
	end

	local cfg = NPCs[npcTypeAttr]
	if cfg == nil then
		warn(string.format('[NPCService] Unknown NPCType "%s" on marker "%s"', npcTypeAttr, inst.Name))
		return
	end

	inst.Transparency = 1
	inst.CanCollide = false
	inst.CanQuery = false
	inst.CanTouch = false

	local respawnAttr = inst:GetAttribute("RespawnTime")
	local respawnTime = if typeof(respawnAttr) == "number" and respawnAttr >= 5
		then respawnAttr
		else cfg.DefaultRespawnTime

	local patrolAttr = inst:GetAttribute("PatrolRadius")
	local patrolRadius = if typeof(patrolAttr) == "number" and patrolAttr >= 4
		then patrolAttr
		else cfg.DefaultPatrolRadius

	local markerRecord: SpawnMarkerRecord = {
		Part = inst,
		NPCType = npcTypeAttr,
		Config = cfg,
		RespawnTime = respawnTime,
		PatrolRadius = patrolRadius,
		SpawnPosition = inst.Position,
		ActiveNpc = nil,
		RespawnThread = nil,
		Destroyed = false,
	}

	markerRecordsByPart[inst] = markerRecord

	inst.Destroying:Connect(function()
		markerRecord.Destroyed = true
		if markerRecord.RespawnThread ~= nil then
			if coroutine.status(markerRecord.RespawnThread) == "suspended" then
				task.cancel(markerRecord.RespawnThread)
			end
			markerRecord.RespawnThread = nil
		end
		if markerRecord.ActiveNpc ~= nil then
			cleanupActiveNpc(markerRecord.ActiveNpc)
		end
		markerRecordsByPart[inst] = nil
	end)

	if serverHasPlayers then
		spawnNpcInternal(markerRecord)
	end
end

local function bindSpawnsFolder(folder: Instance)
	for _, desc in folder:GetDescendants() do
		registerMarkerPart(desc)
	end

	folder.DescendantAdded:Connect(function(desc: Instance)
		registerMarkerPart(desc)
	end)
end

local function spawnMissingMarkers()
	for _, marker in markerRecordsByPart do
		if not marker.Destroyed and marker.ActiveNpc == nil then
			if marker.RespawnThread ~= nil then
				if coroutine.status(marker.RespawnThread) == "suspended" then
					task.cancel(marker.RespawnThread)
				end
				marker.RespawnThread = nil
			end
			spawnNpcInternal(marker)
		end
	end
end

function NPCService.GetActiveCount(): number
	return activeNpcCount
end

function NPCService.SpawnFromMarker(marker: BasePart): Model?
	if not isMainMapPlace() then
		return nil
	end
	if markerRecordsByPart[marker] == nil then
		registerMarkerPart(marker)
	end
	local record = markerRecordsByPart[marker]
	if record == nil then
		return nil
	end
	return spawnNpcInternal(record)
end

function NPCService.DespawnAll()
	for _, marker in markerRecordsByPart do
		if marker.RespawnThread ~= nil then
			if coroutine.status(marker.RespawnThread) == "suspended" then
				task.cancel(marker.RespawnThread)
			end
			marker.RespawnThread = nil
		end
	end

	local snapshot: { ActiveNpcRecord } = {}
	for _, record in activeNpcs do
		table.insert(snapshot, record)
	end
	for _, record in snapshot do
		cleanupActiveNpc(record)
	end
end

function NPCService.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	if not isMainMapPlace() then
		return
	end

	Net.InitServer()
	getOrCreateFolder("ActiveNPCs")

	serverHasPlayers = #Players:GetPlayers() > 0

	local spawnsFolder = Workspace:FindFirstChild("NPCSpawns")
	if spawnsFolder then
		bindSpawnsFolder(spawnsFolder)
	else
		Workspace.ChildAdded:Connect(function(child: Instance)
			if child.Name == "NPCSpawns" then
				bindSpawnsFolder(child)
			end
		end)
	end

	if serverHasPlayers then
		spawnMissingMarkers()
		ensureAiLoopRunning()
	end

	Players.PlayerAdded:Connect(function(_player: Player)
		if not serverHasPlayers then
			serverHasPlayers = true
			spawnMissingMarkers()
			ensureAiLoopRunning()
		end
	end)

	Workspace:GetAttributeChangedSignal("RaidServerMode"):Connect(function()
		if Workspace:GetAttribute("RaidServerMode") == true then
			NPCService.DespawnAll()
		end
	end)

	Players.PlayerRemoving:Connect(function(_player: Player)
		task.defer(function()
			if #Players:GetPlayers() == 0 then
				serverHasPlayers = false
				NPCService.DespawnAll()
			end
		end)
	end)
end

return NPCService
