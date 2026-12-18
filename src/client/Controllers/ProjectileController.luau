--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Projectiles = require(ReplicatedStorage.Shared.configs.Projectiles)
local Ammo = require(ReplicatedStorage.Shared.configs.Ammo)
local BulletMath = require(ReplicatedStorage.Shared.BulletMath)
local Net = require(ReplicatedStorage.Shared.Net)
local State = require(script.Parent.Projectile.ProjectileState)
local FallbackModels = require(script.Parent.Projectile.FallbackModels)
local ProjectileVfx = require(script.Parent.Projectile.ProjectileVfx)
local WeaponModelFactory = require(script.Parent.Combat.WeaponModelFactory)

type PlayerVisualRecord = {
	Model: Model?,
	Motor: Motor6D?,
	Connections: { RBXScriptConnection },
	CharacterConnections: { RBXScriptConnection },
}

local activeVisualsBySimId = State.activeVisualsBySimId
local pendingLocalQueue = State.pendingLocalQueue
local getVfxFolder = FallbackModels.getVfxFolder
local playSoundAtPosition = ProjectileVfx.playSoundAtPosition
local spawnVisualBallistic = ProjectileVfx.spawnVisualBallistic
local onProjectileSpawn = ProjectileVfx.onProjectileSpawn
local onExplosionEffect = ProjectileVfx.onExplosionEffect

local playerVisuals: { [Player]: PlayerVisualRecord } = {}

local isInitialized = false

local ProjectileController = {}

local function clearEquippedVisual(player: Player)
	local rec = playerVisuals[player]
	if rec == nil then
		return
	end
	if rec.Motor ~= nil then
		rec.Motor:Destroy()
		rec.Motor = nil
	end
	if rec.Model ~= nil then
		rec.Model:Destroy()
		rec.Model = nil
	end
end

local function clearCharacterConnections(rec: PlayerVisualRecord)
	for _, conn in rec.CharacterConnections do
		conn:Disconnect()
	end
	table.clear(rec.CharacterConnections)
end

local function refreshEquippedVisual(player: Player)
	local rec = playerVisuals[player]
	if rec == nil then
		return
	end

	clearEquippedVisual(player)

	-- Оружие в руке у всех игроков (у своего в 1-м лице тело скрыто камерой — видна viewmodel).
	local itemId = player:GetAttribute("EquippedItemId")
	if typeof(itemId) ~= "string" or not WeaponModelFactory.HasModel(itemId) then
		return
	end

	local character = player.Character
	if character == nil or character.Parent == nil then
		return
	end

	local rightHand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	if rightHand == nil or not rightHand:IsA("BasePart") then
		return
	end

	local model = WeaponModelFactory.Clone(itemId)
	local handle = if model ~= nil then model.PrimaryPart else nil
	if model == nil or handle == nil then
		return
	end

	local motor = Instance.new("Motor6D")
	motor.Name = "WeaponGripMotor"
	motor.Part0 = rightHand
	motor.Part1 = handle
	motor.C0 = if rightHand.Name == "RightHand" then CFrame.new(0, -0.25, -0.35) else CFrame.new(0, -0.85, -0.35)
	motor.C1 = CFrame.new()
	motor.Parent = rightHand

	model.Name = "EquippedWeaponVisual"
	model.Parent = character

	rec.Model = model
	rec.Motor = motor
end

local function bindCharacter(player: Player, character: Model)
	local rec = playerVisuals[player]
	if rec == nil then
		return
	end

	clearCharacterConnections(rec)
	refreshEquippedVisual(player)

	local childConn = character.ChildAdded:Connect(function(child: Instance)
		if child:IsA("BasePart") and (child.Name == "RightHand" or child.Name == "Right Arm") then
			refreshEquippedVisual(player)
		end
	end)
	table.insert(rec.CharacterConnections, childConn)
end

local function bindPlayer(player: Player)
	if playerVisuals[player] ~= nil then
		return
	end

	local rec: PlayerVisualRecord = {
		Model = nil,
		Motor = nil,
		Connections = {},
		CharacterConnections = {},
	}
	playerVisuals[player] = rec

	table.insert(
		rec.Connections,
		player:GetAttributeChangedSignal("EquippedItemId"):Connect(function()
			refreshEquippedVisual(player)
		end)
	)

	table.insert(
		rec.Connections,
		player.CharacterAdded:Connect(function(character: Model)
			bindCharacter(player, character)
		end)
	)

	table.insert(
		rec.Connections,
		player.CharacterRemoving:Connect(function()
			clearCharacterConnections(rec)
			clearEquippedVisual(player)
		end)
	)

	if player.Character ~= nil then
		bindCharacter(player, player.Character)
	end
end

function ProjectileController.SpawnLocalProjectile(
	projectileConfigId: string,
	origin: Vector3,
	direction: Vector3,
	shooterCharacter: Model,
	speedOverride: number?
): string
	-- projectileConfigId: снаряд из configs/Projectiles или патрон из configs/Ammo (пуля огнестрела).
	local projCfg = Projectiles[projectileConfigId]
	local ammo = Ammo[projectileConfigId]
	local speed: number, gravity: number, drag: number, maxLifetime: number
	if projCfg ~= nil then
		speed = if speedOverride ~= nil then speedOverride else projCfg.Speed
		gravity = projCfg.Gravity
		drag = 0
		maxLifetime = math.min(projCfg.MaxLifetime, Types.MAX_PROJECTILE_LIFETIME)
	elseif ammo ~= nil then
		speed = ammo.MuzzleVelocity
		gravity = BulletMath.AmmoGravity(ammo)
		drag = ammo.Drag
		maxLifetime = BulletMath.AmmoLifetime(ammo)
	else
		return ""
	end

	local unitDir = if direction.Magnitude > 1e-4 then direction.Unit else Vector3.new(0, 0, -1)
	local initialVelocity = unitDir * speed

	local record = spawnVisualBallistic(
		nil,
		projectileConfigId,
		origin,
		initialVelocity,
		gravity,
		maxLifetime,
		{ shooterCharacter, getVfxFolder() },
		drag
	)
	table.insert(pendingLocalQueue, record)
	if projCfg ~= nil and projectileConfigId ~= "arrow" then
		playSoundAtPosition(origin, 1.85, 0.55, 180)
	end

	return record.SimId
end

function ProjectileController.GetActiveVisualCount(): number
	local count = 0
	for _ in activeVisualsBySimId do
		count += 1
	end
	return count
end

function ProjectileController.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	Net.GetEvent(Net.Events.ProjectileSpawn).OnClientEvent:Connect(onProjectileSpawn)
	Net.GetEvent(Net.Events.ExplosionEffect).OnClientEvent:Connect(onExplosionEffect)

	for _, player in Players:GetPlayers() do
		bindPlayer(player)
	end

	Players.PlayerAdded:Connect(bindPlayer)

	Players.PlayerRemoving:Connect(function(player: Player)
		local rec = playerVisuals[player]
		if rec ~= nil then
			clearCharacterConnections(rec)
			clearEquippedVisual(player)
			for _, conn in rec.Connections do
				conn:Disconnect()
			end
			playerVisuals[player] = nil
		end
	end)
end

return ProjectileController
