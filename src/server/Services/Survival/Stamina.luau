--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local DataService = require(ServerScriptService.Server.Services.DataService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local Common = require(ServerScriptService.Server.Services.Survival.Common)

type StaminaState = {
	Stamina: number,
	WantsSprint: boolean,
	IsSprinting: boolean,
	Exhausted: boolean,
	LastSyncAt: number,
	LastSyncedStamina: number,
	-- Ранение (пуля в ноги): множитель скорости до WoundSlowUntil (os.clock).
	WoundSlowMultiplier: number,
	WoundSlowUntil: number,
	-- Присед (Remote CrouchStateRequest): скорость x CROUCH_SPEED_MULTIPLIER, спринт снимает присед.
	Crouching: boolean,
	-- Прицеливание (Remote AimStateRequest): скорость x ADS_SPEED_MULTIPLIER; спринт снимает прицел.
	Aiming: boolean,
	-- os.clock() последнего кадра спринта: CombatService не принимает выстрел SprintToFireDelay после него.
	LastSprintAt: number,
	-- Только DevHook sprint(userId, true): спринт без ввода движения (для проверки в Studio).
	DevForceSprint: boolean,
}

local MOVE_DIRECTION_THRESHOLD = 0.1
local STAMINA_SYNC_INTERVAL = 0.1
local STAMINA_SYNC_DELTA = 0.5
local MAX_HEARTBEAT_DT = 0.25

local isWellFed = Common.IsWellFed
local getPlayerMaxStamina = Common.GetPlayerMaxStamina
local setAttributeIfChanged = Common.SetAttributeIfChanged
local getAliveCharacterParts = Common.GetAliveCharacterParts

local staminaStates: { [Player]: StaminaState } = {}

local Stamina = {}

local function getOrCreateStaminaState(player: Player): StaminaState
	local existing = staminaStates[player]
	if existing ~= nil then
		return existing
	end
	local created: StaminaState = {
		Stamina = Config.MAX_STAMINA,
		WantsSprint = false,
		IsSprinting = false,
		Exhausted = false,
		LastSyncAt = 0,
		LastSyncedStamina = -1,
		WoundSlowMultiplier = 1,
		WoundSlowUntil = 0,
		Crouching = false,
		Aiming = false,
		LastSprintAt = -math.huge,
		DevForceSprint = false,
	}
	staminaStates[player] = created
	return created
end

local function syncStaminaAttributes(player: Player, state: StaminaState, force: boolean)
	if player.Parent ~= Players then
		return
	end
	local maxStamina = getPlayerMaxStamina(player)
	setAttributeIfChanged(player, "IsSprinting", state.IsSprinting)
	setAttributeIfChanged(player, "StaminaExhausted", state.Exhausted)
	setAttributeIfChanged(player, "IsCrouching", state.Crouching)
	setAttributeIfChanged(player, "IsAiming", state.Aiming)
	setAttributeIfChanged(player, "MaxStamina", maxStamina)

	local now = os.clock()
	local rounded = math.floor(state.Stamina * 10 + 0.5) / 10
	local shouldSyncStamina = force
		or state.Stamina <= 0
		or state.Stamina >= maxStamina
		or math.abs(rounded - state.LastSyncedStamina) >= STAMINA_SYNC_DELTA
		or (now - state.LastSyncAt) >= STAMINA_SYNC_INTERVAL

	if shouldSyncStamina then
		setAttributeIfChanged(player, "Stamina", rounded)
		state.LastSyncAt = now
		state.LastSyncedStamina = rounded
	end
end

-- Единственный владелец WalkSpeed игрока: спринт / присед x прицел * min(SlowMultiplier ловушек, ранение в ноги).
local function applyCharacterWalkSpeed(humanoid: Humanoid, state: StaminaState)
	local baseSpeed = if state.IsSprinting
		then Config.SPRINT_WALK_SPEED
		elseif state.Crouching then Config.BASE_WALK_SPEED * Config.CROUCH_SPEED_MULTIPLIER
		else Config.BASE_WALK_SPEED
	if state.Aiming and not state.IsSprinting then
		baseSpeed *= Config.ADS_SPEED_MULTIPLIER
	end
	local slowAttr = humanoid:GetAttribute("SlowMultiplier")
	local slow = if typeof(slowAttr) == "number" and slowAttr > 0 and slowAttr < 1 then slowAttr else 1
	if os.clock() < state.WoundSlowUntil then
		slow = math.min(slow, state.WoundSlowMultiplier)
	end
	local targetSpeed = if slow < 1 then math.max(2, baseSpeed * slow) else baseSpeed
	if math.abs(humanoid.WalkSpeed - targetSpeed) > 0.01 then
		humanoid.WalkSpeed = targetSpeed
	end
end

local function onSprintStateRequest(player: Player, wantsSprintAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.SprintStateRequest) then
		return
	end
	if typeof(wantsSprintAny) ~= "boolean" then
		SecurityService.LogSuspicious(player, Net.Events.SprintStateRequest, "invalid sprint flag")
		return
	end
	if DataService.IsTeleporting(player) or SecurityService.IsTeleportLocked(player) then
		Stamina.ResetSprintState(player, false)
		return
	end

	local state = getOrCreateStaminaState(player)
	local wantsSprint = wantsSprintAny :: boolean
	state.WantsSprint = wantsSprint

	if not wantsSprint and state.IsSprinting then
		state.IsSprinting = false
		local _, _, humanoid = getAliveCharacterParts(player)
		if humanoid ~= nil then
			applyCharacterWalkSpeed(humanoid, state)
		end
		syncStaminaAttributes(player, state, true)
	end
end

local function stepStamina(dt: number)
	local clampedDt = math.min(dt, MAX_HEARTBEAT_DT)
	if clampedDt <= 0 then
		return
	end

	for _, player in Players:GetPlayers() do
		local state = getOrCreateStaminaState(player)
		local _, _, humanoid = getAliveCharacterParts(player)
		if humanoid == nil or DataService.IsTeleporting(player) or SecurityService.IsTeleportLocked(player) then
			if state.IsSprinting or state.WantsSprint or state.Crouching or state.Aiming then
				Stamina.ResetSprintState(player, false)
			end
			continue
		end

		local isMoving = humanoid.MoveDirection.Magnitude > MOVE_DIRECTION_THRESHOLD or state.DevForceSprint
		local canStart = (not state.Exhausted) and (state.Stamina >= Config.STAMINA_MIN_TO_SPRINT)
		local canContinue = state.IsSprinting and not state.Exhausted and (state.Stamina > 0)
		local shouldSprint = state.WantsSprint and isMoving and (canContinue or canStart)
		local stateChanged = (shouldSprint ~= state.IsSprinting)

		local maxStamina = getPlayerMaxStamina(player)
		if state.Stamina > maxStamina then
			state.Stamina = maxStamina
		end

		if shouldSprint then
			state.IsSprinting = true
			state.LastSprintAt = os.clock()
			if state.Crouching or state.Aiming then
				state.Crouching = false
				state.Aiming = false
				stateChanged = true
			end
			state.Stamina = math.max(0, state.Stamina - Config.STAMINA_DRAIN_PER_SEC * clampedDt)
			if state.Stamina <= 0 then
				state.Stamina = 0
				state.IsSprinting = false
				state.Exhausted = true
				stateChanged = true
			end
		else
			state.IsSprinting = false
			local regenRate = Config.STAMINA_REGEN_BASE
			local data = DataService.GetData(player)
			if data ~= nil then
				if data.Stats.Hunger <= 0 or data.Stats.Thirst <= 0 then
					regenRate = Config.STAMINA_REGEN_STARVING
				elseif isWellFed(data.Stats) then
					regenRate = Config.STAMINA_REGEN_WELL_FED
				end
			end
			state.Stamina = math.min(maxStamina, state.Stamina + regenRate * clampedDt)
			if state.Exhausted and state.Stamina >= Config.STAMINA_MIN_TO_SPRINT then
				state.Exhausted = false
				stateChanged = true
			end
		end

		applyCharacterWalkSpeed(humanoid, state)
		syncStaminaAttributes(player, state, stateChanged)
	end
end

function Stamina.GetMaxStamina(player: Player): number
	return getPlayerMaxStamina(player)
end

function Stamina.GetStamina(player: Player): number
	local state = staminaStates[player]
	if state ~= nil then
		return state.Stamina
	end
	return getPlayerMaxStamina(player)
end

function Stamina.AddStamina(player: Player, amount: number)
	if player.Parent ~= Players then
		return
	end
	if not SecurityService.IsFiniteNumber(amount) then
		return
	end
	local state = getOrCreateStaminaState(player)
	local maxStamina = getPlayerMaxStamina(player)
	state.Stamina = math.clamp(state.Stamina + amount, 0, maxStamina)
	if state.Exhausted and state.Stamina >= Config.STAMINA_MIN_TO_SPRINT then
		state.Exhausted = false
	end
	syncStaminaAttributes(player, state, true)
end

function Stamina.ResetSprintState(player: Player, refillStamina: boolean)
	local state = getOrCreateStaminaState(player)
	state.WantsSprint = false
	state.IsSprinting = false
	state.Exhausted = false
	state.Crouching = false
	state.Aiming = false
	state.DevForceSprint = false
	if refillStamina then
		state.Stamina = getPlayerMaxStamina(player)
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid and humanoid.Health > 0 then
		applyCharacterWalkSpeed(humanoid, state)
	end
	syncStaminaAttributes(player, state, true)
end

-- Временное замедление от ранения; повторное попадание продлевает и берёт сильнейший множитель.
function Stamina.ApplyWoundSlow(player: Player, multiplier: number, duration: number)
	if not SecurityService.IsFiniteNumber(multiplier) or not SecurityService.IsFiniteNumber(duration) then
		return
	end
	if multiplier <= 0 or multiplier >= 1 or duration <= 0 or player.Parent ~= Players then
		return
	end
	local state = getOrCreateStaminaState(player)
	local now = os.clock()
	local active = now < state.WoundSlowUntil
	state.WoundSlowMultiplier = if active then math.min(state.WoundSlowMultiplier, multiplier) else multiplier
	state.WoundSlowUntil = math.max(state.WoundSlowUntil, now + duration)
	local _, _, humanoid = getAliveCharacterParts(player)
	if humanoid ~= nil then
		applyCharacterWalkSpeed(humanoid, state)
	end
end

local function onCrouchStateRequest(player: Player, wantsCrouchAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.CrouchStateRequest) then
		return
	end
	if typeof(wantsCrouchAny) ~= "boolean" then
		SecurityService.LogSuspicious(player, Net.Events.CrouchStateRequest, "invalid crouch flag")
		return
	end
	Stamina.SetCrouching(player, wantsCrouchAny :: boolean)
end

-- Присед: в спринте нельзя (сначала отпусти спринт); мёртвому/телепортируемому — сброс.
function Stamina.SetCrouching(player: Player, crouching: boolean)
	if player.Parent ~= Players then
		return
	end
	local state = getOrCreateStaminaState(player)
	local _, _, humanoid = getAliveCharacterParts(player)
	if humanoid == nil or DataService.IsTeleporting(player) or SecurityService.IsTeleportLocked(player) then
		crouching = false
	end
	if crouching and state.IsSprinting then
		return
	end
	if state.Crouching == crouching then
		return
	end
	state.Crouching = crouching
	if humanoid ~= nil then
		applyCharacterWalkSpeed(humanoid, state)
	end
	syncStaminaAttributes(player, state, true)
end

local function onAimStateRequest(player: Player, wantsAimAny: any)
	if not SecurityService.CheckRateLimit(player, Net.Events.AimStateRequest) then
		return
	end
	if typeof(wantsAimAny) ~= "boolean" then
		SecurityService.LogSuspicious(player, Net.Events.AimStateRequest, "invalid aim flag")
		return
	end
	Stamina.SetAiming(player, wantsAimAny :: boolean)
end

-- Прицел только замедляет (выгоды от подделки нет); в спринте не включается, мёртвому/телепортируемому — сброс.
function Stamina.SetAiming(player: Player, aiming: boolean)
	if player.Parent ~= Players then
		return
	end
	local state = getOrCreateStaminaState(player)
	local _, _, humanoid = getAliveCharacterParts(player)
	if humanoid == nil or DataService.IsTeleporting(player) or SecurityService.IsTeleportLocked(player) then
		aiming = false
	end
	if (aiming and state.IsSprinting) or state.Aiming == aiming then
		return
	end
	state.Aiming = aiming
	if humanoid ~= nil then
		applyCharacterWalkSpeed(humanoid, state)
	end
	syncStaminaAttributes(player, state, true)
end

function Stamina.IsAiming(player: Player): boolean
	local state = staminaStates[player]
	return state ~= nil and state.Aiming
end

function Stamina.IsCrouching(player: Player): boolean
	local state = staminaStates[player]
	return state ~= nil and state.Crouching
end

-- Огнестрел: в спринте и `delay` секунд после него выстрел не принимается.
function Stamina.IsFireLockedBySprint(player: Player, delay: number): boolean
	local state = staminaStates[player]
	if state == nil then
		return false
	end
	return state.IsSprinting or (os.clock() - state.LastSprintAt) < delay
end

-- Только DevHook: принудительный спринт без ввода движения (стамина тратится как обычно).
function Stamina.DevSetSprint(player: Player, enabled: boolean)
	local state = getOrCreateStaminaState(player)
	state.DevForceSprint = enabled
	state.WantsSprint = enabled
	if not enabled and state.IsSprinting then
		state.IsSprinting = false
		local _, _, humanoid = getAliveCharacterParts(player)
		if humanoid ~= nil then
			applyCharacterWalkSpeed(humanoid, state)
		end
		syncStaminaAttributes(player, state, true)
	end
end

function Stamina.Forget(player: Player)
	staminaStates[player] = nil
end

Stamina.GetOrCreateState = getOrCreateStaminaState
Stamina.SyncAttributes = syncStaminaAttributes
Stamina.OnSprintStateRequest = onSprintStateRequest
Stamina.OnCrouchStateRequest = onCrouchStateRequest
Stamina.OnAimStateRequest = onAimStateRequest
Stamina.Step = stepStamina

return Stamina
