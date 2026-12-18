--!strict
-- Вспышка и звук выстрела (COMBAT_PLAN, Фаза 3). Свой выстрел — вспышка на `Muzzle` viewmodel и 2D-звук;
-- чужой (ProjectileSpawn другого игрока, hitscan NPC) — вспышка на его оружии и звук с затуханием, понижением
-- тона и задержкой по дистанции. Звуки — только из реестра в configs/WeaponFeel.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)
local WeaponFeel = require(ReplicatedStorage.Shared.configs.WeaponFeel)
local WeaponFeelMath = require(ReplicatedStorage.Shared.WeaponFeelMath)
local FallbackModels = require(script.Parent.Parent.Projectile.FallbackModels)
local WeaponModelFactory = require(script.Parent.WeaponModelFactory)

type FeelConfig = WeaponFeel.FeelConfig

local G = WeaponFeel.GLOBAL
local FLASH_COLOR = Color3.fromRGB(255, 205, 120)
local SOUND_LIFETIME = 3

local lastRemoteShotAt: { [Player]: number } = {}
local isInitialized = false

local ShotFx = {}

-- parent: модель, которую двигают PivotTo (viewmodel) — вспышка едет вместе с ней; иначе — папка VFX.
local function spawnFlash(feel: FeelConfig, worldCFrame: CFrame, parent: Instance)
	if feel.FlashSize <= 0 then
		return
	end
	local flash = Instance.new("Part")
	flash.Name = "MuzzleFlash"
	flash.Shape = Enum.PartType.Ball
	flash.Size = Vector3.one * feel.FlashSize
	flash.CFrame = worldCFrame
	flash.Material = Enum.Material.Neon
	flash.Color = FLASH_COLOR
	flash.Transparency = 0.15
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.CastShadow = false

	local light = Instance.new("PointLight")
	light.Color = FLASH_COLOR
	light.Brightness = feel.FlashBrightness
	light.Range = feel.FlashRange
	light.Shadows = false
	light.Parent = flash

	flash.Parent = parent
	task.delay(G.FlashTime, function()
		flash:Destroy()
	end)
end

local function playSound(feel: FeelConfig, parent: Instance, volume: number, pitch: number, maxDistance: number?)
	local soundId = feel.ShotSoundId
	if soundId == nil or volume <= 0.001 then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = "ShotSound"
	sound.SoundId = soundId
	sound.Volume = volume
	sound.PlaybackSpeed = pitch
	if maxDistance ~= nil then
		-- Затухание считаем сами (RemoteShotAudio); движок только панорамирует.
		sound.RollOffMode = Enum.RollOffMode.Linear
		sound.RollOffMinDistance = maxDistance
		sound.RollOffMaxDistance = maxDistance + 1
	end
	sound.Parent = parent
	sound:Play()
	task.delay(SOUND_LIFETIME, function()
		sound:Destroy()
	end)
end

function ShotFx.LocalShot(weaponId: string, viewmodel: Model?, muzzle: Attachment?)
	local feel = WeaponFeel.Get(weaponId)
	if feel == nil then
		return
	end
	if viewmodel ~= nil and muzzle ~= nil then
		spawnFlash(feel, muzzle.WorldCFrame, viewmodel)
	end
	playSound(feel, SoundService, feel.ShotVolume, feel.ShotPitch, nil)
end

local function findRemoteMuzzle(shooter: Player?): Attachment?
	local character = if shooter ~= nil then shooter.Character else nil
	local visual = if character ~= nil then character:FindFirstChild("EquippedWeaponVisual") else nil
	if visual == nil or not visual:IsA("Model") then
		return nil
	end
	return WeaponModelFactory.GetMuzzle(visual)
end

-- Чужой выстрел: feelId — запись WeaponFeel, чей звук/вспышку взять.
function ShotFx.RemoteShot(feelId: string, origin: Vector3, shooter: Player?)
	local feel = WeaponFeel.Get(feelId)
	local camera = Workspace.CurrentCamera
	if feel == nil or camera == nil then
		return
	end
	local muzzle = findRemoteMuzzle(shooter)
	local flashAt = if muzzle ~= nil then muzzle.WorldCFrame else CFrame.new(origin)
	spawnFlash(feel, flashAt, FallbackModels.getVfxFolder())

	local distance = (camera.CFrame.Position - origin).Magnitude
	local volume, pitch, delay =
		WeaponFeelMath.RemoteShotAudio(distance, G.RemoteShotMaxDistance, G.RemoteFarPitch, G.SpeedOfSound)
	if volume <= 0 or feel.ShotSoundId == nil then
		return
	end
	task.delay(delay, function()
		local anchor = Instance.new("Attachment")
		anchor.Name = "RemoteShotAnchor"
		anchor.Position = origin -- Terrain в начале координат
		anchor.Parent = Workspace.Terrain
		playSound(feel, anchor, feel.ShotVolume * volume, feel.ShotPitch * pitch, G.RemoteShotMaxDistance)
		task.delay(SOUND_LIFETIME, function()
			anchor:Destroy()
		end)
	end)
end

local function onProjectileSpawn(
	_projectileId: any,
	shooterAny: any,
	configIdAny: any,
	originAny: any,
	_velocity: any,
	_gravity: any,
	_drag: any
)
	if typeof(shooterAny) ~= "Instance" or shooterAny == Players.LocalPlayer then
		return
	end
	local shooterInstance = shooterAny :: Instance
	if not shooterInstance:IsA("Player") then
		return
	end
	if typeof(configIdAny) ~= "string" or typeof(originAny) ~= "Vector3" then
		return
	end
	local feelId = WeaponFeel.AMMO_SOUND_SOURCE[configIdAny :: string]
	if feelId == nil then
		return
	end
	local shooter = shooterInstance :: Player
	local now = os.clock()
	if now - (lastRemoteShotAt[shooter] or -math.huge) < G.RemoteShotDedupe then
		return -- дробь: одна вспышка и один звук на выстрел
	end
	lastRemoteShotAt[shooter] = now
	ShotFx.RemoteShot(feelId, originAny :: Vector3, shooter)
end

function ShotFx.Init()
	if isInitialized then
		return
	end
	isInitialized = true
	Net.GetEvent(Net.Events.ProjectileSpawn).OnClientEvent:Connect(onProjectileSpawn)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastRemoteShotAt[player] = nil
	end)
end

return ShotFx
