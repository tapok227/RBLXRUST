--!strict
-- Огнестрел: серверные пули (Ballistics.Spawn) со скоростью, падением и затуханием из configs/Ammo,
-- зоны попадания (configs/HitZones), ранения: ноги -> замедление, грудь/живот -> шанс кровотечения.
-- Визуал клиентам — тот же ProjectileSpawn, что у стрел (projectileConfigId = AmmoId).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Ammo = require(ReplicatedStorage.Shared.configs.Ammo)
local HitZones = require(ReplicatedStorage.Shared.configs.HitZones)
local Ballistics = require(ReplicatedStorage.Shared.Ballistics)
local BulletMath = require(ReplicatedStorage.Shared.BulletMath)
local Net = require(ReplicatedStorage.Shared.Net)
local Services = ServerScriptService.Server.Services
local BaseService = require(Services.BaseService)
local CreativeService = require(Services.CreativeService)
local RaidService = require(Services.RaidService)
local SurvivalService = require(Services.SurvivalService)
local Validation = require(Services.Combat.Validation)
local Dummies = require(Services.Combat.Dummies)
local Ranged = require(Services.Combat.Ranged)

type WeaponConfig = Types.WeaponConfig
type AmmoConfig = Types.AmmoConfig

local activeBulletsByPlayer: { [Player]: number } = {}
local nextBulletSeq = 0
local rng = Random.new()

local Firearms = {}

-- Огнестрел = есть AmmoId в configs/Ammo и нет ProjectileId (стрелы/ракеты идут через Ranged).
function Firearms.GetAmmo(weapon: WeaponConfig): AmmoConfig?
	if weapon.ProjectileId ~= nil or weapon.AmmoId == nil then
		return nil
	end
	return Ammo[weapon.AmmoId]
end

-- Под SecurityService.RunLocked: CanFire до списания патрона, Reserve — после.
function Firearms.CanFire(player: Player, ammo: AmmoConfig): boolean
	local active = activeBulletsByPlayer[player] or 0
	return active + BulletMath.PelletCount(ammo) <= Types.MAX_ACTIVE_BULLETS_PER_PLAYER
end

function Firearms.Reserve(player: Player, ammo: AmmoConfig)
	activeBulletsByPlayer[player] = (activeBulletsByPlayer[player] or 0) + BulletMath.PelletCount(ammo)
end

function Firearms.Forget(player: Player)
	activeBulletsByPlayer[player] = nil
end

local function releaseSlot(player: Player)
	local active = activeBulletsByPlayer[player]
	if active ~= nil then
		activeBulletsByPlayer[player] = math.max(0, active - 1)
	end
end

local function applyWound(targetPlayer: Player, humanoid: Humanoid, zone: Types.HitZone, ammo: AmmoConfig)
	if humanoid.Health <= 0 then
		return
	end
	if zone == "Legs" then
		SurvivalService.ApplyWoundSlow(targetPlayer, HitZones.LegSlow.WalkSpeedMultiplier, HitZones.LegSlow.Duration)
	elseif BulletMath.CanBleed(zone) and rng:NextNumber() < ammo.BleedChance then
		SurvivalService.ApplyBleeding(targetPlayer, HitZones.Bleed.Duration, HitZones.Bleed.Dps)
	end
end

type Shot = {
	Player: Player,
	Character: Model,
	WeaponId: string,
	Ammo: AmmoConfig,
	DamageMultiplier: number,
	Origin: Vector3,
	Direction: Vector3,
}

local function onBulletHit(shot: Shot, hitResult: RaycastResult, velocity: Vector3, elapsed: number)
	local player = shot.Player
	local ammo = shot.Ammo
	local didHit = false
	local isHeadshot = false
	local targetModel, targetHumanoid = Validation.FindTargetCharacter(hitResult.Instance)
	if targetModel ~= nil and targetHumanoid ~= nil and targetModel ~= shot.Character and targetHumanoid.Health > 0 then
		didHit = true
		local zone = Ballistics.ClassifyHitZone(hitResult.Instance)
		isHeadshot = zone == "Head"
		local speedRatio = velocity.Magnitude / ammo.MuzzleVelocity
		local damage = BulletMath.ComputeBulletDamage(ammo, shot.DamageMultiplier, zone, speedRatio)
		local offset = hitResult.Position - shot.Origin
		local drop = (shot.Origin + shot.Direction * offset:Dot(shot.Direction)).Y - hitResult.Position.Y
		targetModel:SetAttribute("LastAttackerUserId", player.UserId)
		CreativeService.ApplyPlayerDamage(targetHumanoid, damage)
		Dummies.ReportHit(
			targetModel,
			hitResult.Instance,
			damage,
			offset.Magnitude,
			player,
			{ FlightTime = elapsed, Drop = drop }
		)
		local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
		if targetPlayer ~= nil then
			RaidService.NotifyRaiderDamaged(targetPlayer)
			applyWound(targetPlayer, targetHumanoid, zone, ammo)
		end
	else
		local buildUid = Validation.FindBuildPieceUid(hitResult.Instance)
		if buildUid ~= nil then
			didHit = BaseService.DamagePiece(buildUid, ammo.StructureDamage, "Bullet", player)
		else
			local raidUid = Validation.FindRaidPieceUid(hitResult.Instance)
			if raidUid ~= nil then
				didHit = RaidService.DamageRaidPiece(raidUid, ammo.StructureDamage, "Bullet", player)
			end
		end
	end

	if didHit and player.Parent == Players then
		Net.GetEvent(Net.Events.AttackEffect)
			:FireClient(player, player, shot.WeaponId, shot.Origin, hitResult.Position, true, isHeadshot)
	end
end

-- safeOrigin уже проверен (Validation.ValidateAttackOrigin); слоты зарезервированы Reserve.
function Firearms.Fire(
	player: Player,
	character: Model,
	weaponId: string,
	weapon: WeaponConfig,
	ammo: AmmoConfig,
	safeOrigin: Vector3,
	unitDir: Vector3
)
	local ammoId = weapon.AmmoId :: string
	local pellets = BulletMath.PelletCount(ammo)
	local gravity = BulletMath.AmmoGravity(ammo)
	local lifetime = BulletMath.AmmoLifetime(ammo)
	local exclude = Validation.BuildServerExcludeList(character)

	for _ = 1, pellets do
		local dir = if pellets > 1 then BulletMath.SpreadDirection(unitDir, ammo.PelletSpreadDeg or 0, rng) else unitDir
		local shot: Shot = {
			Player = player,
			Character = character,
			WeaponId = weaponId,
			Ammo = ammo,
			DamageMultiplier = weapon.DamageMultiplier or 1,
			Origin = safeOrigin,
			Direction = dir,
		}
		nextBulletSeq += 1
		local bulletId = string.format("blt_%d_%d", player.UserId, nextBulletSeq)
		local velocity = dir * ammo.MuzzleVelocity
		Ranged.BroadcastProjectileSpawn(bulletId, player, ammoId, safeOrigin, velocity, gravity, ammo.Drag)

		local released = false
		local function release()
			if not released then
				released = true
				releaseSlot(player)
			end
		end

		Ballistics.Spawn({
			Id = bulletId,
			Origin = safeOrigin,
			InitialVelocity = velocity,
			Gravity = gravity,
			Drag = ammo.Drag,
			MaxLifetime = lifetime,
			ExcludeInstances = exclude,
			BlockOnSmoke = true,
			OnHit = function(hitResult: RaycastResult, hitVelocity: Vector3, elapsed: number)
				release()
				onBulletHit(shot, hitResult, hitVelocity, elapsed)
			end,
			OnExpire = function()
				release()
			end,
		})
	end
end

return Firearms
