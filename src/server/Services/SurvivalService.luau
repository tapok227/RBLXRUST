--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(ReplicatedStorage.Shared.Net)
local Janitor = require(ReplicatedStorage.Shared.Janitor)
local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local LootService = require(ServerScriptService.Server.Services.LootService)
local CraftingService = require(ServerScriptService.Server.Services.CraftingService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local Common = require(ServerScriptService.Server.Services.Survival.Common)
local Stamina = require(ServerScriptService.Server.Services.Survival.Stamina)
local Bleeding = require(ServerScriptService.Server.Services.Survival.Bleeding)
local LootBag = require(ServerScriptService.Server.Services.Survival.LootBag)
local Vitals = require(ServerScriptService.Server.Services.Survival.Vitals)
local ConsumableUse = require(ServerScriptService.Server.Services.Survival.ConsumableUse)

type SurvivalStats = Types.SurvivalStats
type LootContainerState = Types.LootContainerState
type PlayerData = Types.PlayerData

local DAMAGE_EPSILON = 0.01

local isWellFed = Common.IsWellFed
local syncPlayerAttributes = Common.SyncPlayerAttributes
local syncStaminaAttributes = Stamina.SyncAttributes
local getOrCreateStaminaState = Stamina.GetOrCreateState
local hasAnySlots = LootBag.HasAnySlots
local getOrCreateLootFolder = LootBag.GetOrCreateLootFolder
local spawnLootContainer = LootBag.SpawnLootContainer

local playerJanitors: { [Player]: Janitor.Janitor } = {}
local characterJanitors: { [Player]: Janitor.Janitor } = {}
local appliedCharacters: { [Model]: boolean } = {}
local pendingRespawnReset: { [Player]: boolean } = {}
local lastDamageAt: { [Player]: number } = {}
local hpRegenAccum: { [Player]: number } = {}
local isInitialized = false

Vitals.Bind({
	LastDamageAt = lastDamageAt,
	HpRegenAccum = hpRegenAccum,
})

local SurvivalService = {}

SurvivalService.ApplyConsumableEffects = ConsumableUse.ApplyConsumableEffects
SurvivalService.ApplyBleeding = Bleeding.ApplyBleeding
SurvivalService.ClearBleeding = Bleeding.ClearBleeding
SurvivalService.GetMaxStamina = Stamina.GetMaxStamina
SurvivalService.GetStamina = Stamina.GetStamina
SurvivalService.AddStamina = Stamina.AddStamina
SurvivalService.ResetSprintState = Stamina.ResetSprintState
SurvivalService.ApplyWoundSlow = Stamina.ApplyWoundSlow

local function applyStatsToCharacter(player: Player, character: Model, data: PlayerData)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local defaultHealthScript = character:FindFirstChild("Health")
	if defaultHealthScript then
		defaultHealthScript:Destroy()
	end

	humanoid.MaxHealth = Types.MAX_HEALTH

	if pendingRespawnReset[player] or data.Stats.Health <= 0 then
		pendingRespawnReset[player] = false
		data.Stats.Health = Types.RESPAWN_HEALTH
		data.Stats.Hunger = Types.RESPAWN_HUNGER
		data.Stats.Thirst = Types.RESPAWN_THIRST
		if player:GetAttribute("InSelfRaid") ~= true then
			data.Stats.WellFedEndTime = 0
			data.Stats.WellFedStaminaMult = 1.0
		end
		lastDamageAt[player] = 0
		SurvivalService.ClearBleeding(player)
	end

	humanoid.Health = math.clamp(data.Stats.Health, 1, humanoid.MaxHealth)
	data.Stats.Health = humanoid.Health
	appliedCharacters[character] = true
	hpRegenAccum[player] = 0
	SurvivalService.ResetSprintState(player, true)
	syncPlayerAttributes(player, data.Stats)
end

local function bindCharacter(player: Player, character: Model)
	local existingCharJanitor = characterJanitors[player]
	if existingCharJanitor then
		existingCharJanitor:Cleanup()
	else
		existingCharJanitor = Janitor.new()
		characterJanitors[player] = existingCharJanitor
	end

	local charJanitor = existingCharJanitor :: Janitor.Janitor
	charJanitor:Add(function()
		appliedCharacters[character] = nil
	end)

	local humanoidInstance = character:FindFirstChildOfClass("Humanoid")
	if not humanoidInstance then
		humanoidInstance = character:WaitForChild("Humanoid", 10)
	end
	if not humanoidInstance or not humanoidInstance:IsA("Humanoid") then
		return
	end
	if player.Character ~= character then
		return
	end

	local humanoid = humanoidInstance :: Humanoid
	local diedHandled = false
	if CreativeService.IsCreative(player) then
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	end

	local data = DataService.GetData(player)
	if data ~= nil then
		applyStatsToCharacter(player, character, data)
	else
		SurvivalService.ResetSprintState(player, true)
	end

	local lastHealth = humanoid.Health

	charJanitor:Add(humanoid.HealthChanged:Connect(function(newHealth: number)
		if CreativeService.IsCreative(player) and newHealth < 1 then
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
			humanoid.Health = 1
			newHealth = 1
		end
		local prevHealth = lastHealth
		lastHealth = newHealth
		if not appliedCharacters[character] then
			return
		end
		if newHealth < prevHealth - DAMAGE_EPSILON then
			lastDamageAt[player] = os.clock()
			hpRegenAccum[player] = 0
		end
		local currentData = DataService.GetData(player)
		if currentData ~= nil then
			currentData.Stats.Health = math.clamp(newHealth, 0, humanoid.MaxHealth)
		end
	end))

	charJanitor:Add(humanoid.Died:Connect(function()
		if diedHandled then
			return
		end
		diedHandled = true
		appliedCharacters[character] = nil

		pendingRespawnReset[player] = true
		hpRegenAccum[player] = 0
		SurvivalService.ResetSprintState(player, false)
		SurvivalService.ClearBleeding(player)
		LootService.CloseContainerForPlayer(player, true)

		local currentData = DataService.GetData(player)
		if currentData ~= nil then
			currentData.Stats.Health = 0
		end

		local hrp = character:FindFirstChild("HumanoidRootPart")
		local deathPosition = if hrp and hrp:IsA("BasePart") then hrp.Position else character:GetPivot().Position

		if
			DataService.IsTeleporting(player)
			or SecurityService.IsTeleportLocked(player)
			or DataService.GetData(player) == nil
			or player:GetAttribute("InSelfRaid") == true
		then
			return
		end

		SecurityService.RunLocked(player, "PlayerDeath", function()
			CraftingService.CancelCraftForPlayer(player, true, true)
			local droppedSlots = InventoryService.ClearInventory(player)
			if hasAnySlots(droppedSlots) then
				spawnLootContainer(player.Name, deathPosition, droppedSlots, character)
			end
		end)
	end))
end

local function bindPlayer(player: Player)
	if playerJanitors[player] ~= nil then
		return
	end

	local janitor = Janitor.new()
	playerJanitors[player] = janitor

	syncStaminaAttributes(player, getOrCreateStaminaState(player), true)

	janitor:Add(player:GetAttributeChangedSignal("InRaid"):Connect(function()
		SurvivalService.ResetSprintState(player, true)
	end))

	janitor:Add(player.CharacterAdded:Connect(function(character: Model)
		task.spawn(bindCharacter, player, character)
	end))

	janitor:Add(player.CharacterRemoving:Connect(function(character: Model)
		appliedCharacters[character] = nil
		hpRegenAccum[player] = 0
		SurvivalService.ResetSprintState(player, false)
		local existingCharJanitor = characterJanitors[player]
		if existingCharJanitor then
			existingCharJanitor:Cleanup()
		end
	end))

	if player.Character then
		task.spawn(bindCharacter, player, player.Character)
	end
end

local function onPlayerDataLoaded(player: Player, data: PlayerData)
	syncPlayerAttributes(player, data.Stats)
	local character = player.Character
	if character then
		applyStatsToCharacter(player, character, data)
	end
end

function SurvivalService.IsWellFed(player: Player): boolean
	local data = DataService.GetData(player)
	if data == nil then
		return false
	end
	return isWellFed(data.Stats)
end

function SurvivalService.GetStats(player: Player): SurvivalStats?
	local data = DataService.GetData(player)
	if not data then
		return nil
	end
	return {
		Health = data.Stats.Health,
		Hunger = data.Stats.Hunger,
		Thirst = data.Stats.Thirst,
		WellFedEndTime = data.Stats.WellFedEndTime,
		WellFedStaminaMult = data.Stats.WellFedStaminaMult,
	}
end

function SurvivalService.GetContainerState(containerId: string): LootContainerState?
	return LootService.GetContainerState(containerId)
end

function SurvivalService.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	Net.InitServer()
	getOrCreateLootFolder()

	Net.GetEvent(Net.Events.UseConsumable).OnServerEvent:Connect(ConsumableUse.OnUseConsumable)
	Net.GetEvent(Net.Events.SprintStateRequest).OnServerEvent:Connect(Stamina.OnSprintStateRequest)
	Net.GetEvent(Net.Events.CrouchStateRequest).OnServerEvent:Connect(Stamina.OnCrouchStateRequest)
	Net.GetEvent(Net.Events.AimStateRequest).OnServerEvent:Connect(Stamina.OnAimStateRequest)

	Players.PlayerAdded:Connect(bindPlayer)
	for _, player in Players:GetPlayers() do
		bindPlayer(player)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		LootService.CloseContainerForPlayer(player, false)
		Bleeding.Forget(player)
		ConsumableUse.Forget(player)
		pendingRespawnReset[player] = nil
		Stamina.Forget(player)
		lastDamageAt[player] = nil
		hpRegenAccum[player] = nil

		local charJanitor = characterJanitors[player]
		if charJanitor then
			charJanitor:Destroy()
			characterJanitors[player] = nil
		end

		local pJanitor = playerJanitors[player]
		if pJanitor then
			pJanitor:Destroy()
			playerJanitors[player] = nil
		end
	end)

	DataService.OnBeforeUnload(function(player: Player, data: PlayerData)
		SurvivalService.ResetSprintState(player, false)
		local character = player.Character
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		if humanoid then
			data.Stats.Health = math.clamp(humanoid.Health, 0, humanoid.MaxHealth)
		end
	end)

	DataService.OnDataLoaded(onPlayerDataLoaded)

	RunService.Heartbeat:Connect(Stamina.Step)

	task.spawn(function()
		while true do
			task.wait(Types.SURVIVAL_TICK_INTERVAL)
			Vitals.Step()
		end
	end)
end

return SurvivalService
