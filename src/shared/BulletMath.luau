--!strict
-- Чистая математика пуль огнестрела (configs/Ammo): гравитация и время жизни патрона, время полёта и падение,
-- урон по зоне с потерей скорости, число дробин и разброс. Симуляция полёта — Ballistics.Spawn.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local HitZones = require(ReplicatedStorage.Shared.configs.HitZones)
local Ballistics = require(ReplicatedStorage.Shared.Ballistics)

type AmmoConfig = Types.AmmoConfig

local MIN_DRAG = 1e-6
local LIFETIME_MARGIN = 1.05
local MIN_LIFETIME = 0.05

local BulletMath = {}

function BulletMath.AmmoGravity(ammo: AmmoConfig): number
	return Types.BULLET_BASE_GRAVITY * math.max(0, ammo.GravityScale)
end

-- Горизонтальный выстрел: время до дистанции и падение (studs). Пуля не долетает (drag) -> nil, nil.
function BulletMath.EstimateFlight(
	muzzleVelocity: number,
	gravity: number,
	drag: number,
	distance: number
): (number?, number?)
	if muzzleVelocity <= 0 or distance < 0 then
		return nil, nil
	end
	if drag <= MIN_DRAG then
		local t = distance / muzzleVelocity
		return t, 0.5 * gravity * t * t
	end
	local ratio = drag * distance / muzzleVelocity
	if ratio >= 1 then
		return nil, nil
	end
	local t = -math.log(1 - ratio) / drag
	local drop = gravity / drag * t - gravity / (drag * drag) * (1 - math.exp(-drag * t))
	return t, drop
end

-- Время жизни пули = полёт до MaxRange (+5%), не больше Types.MAX_PROJECTILE_LIFETIME.
function BulletMath.AmmoLifetime(ammo: AmmoConfig): number
	local t = BulletMath.EstimateFlight(ammo.MuzzleVelocity, BulletMath.AmmoGravity(ammo), ammo.Drag, ammo.MaxRange)
	if t == nil then
		return Types.MAX_PROJECTILE_LIFETIME
	end
	return math.clamp(t * LIFETIME_MARGIN, MIN_LIFETIME, Types.MAX_PROJECTILE_LIFETIME)
end

function BulletMath.PelletCount(ammo: AmmoConfig): number
	return math.clamp(math.floor(ammo.Pellets or 1), 1, Types.MAX_PELLETS_PER_SHOT)
end

-- speedRatio = |v_impact| / MuzzleVelocity: пуля теряет урон вместе со скоростью (не ниже MinVelocityDamageScale).
function BulletMath.ComputeBulletDamage(
	ammo: AmmoConfig,
	damageMultiplier: number,
	zone: Types.HitZone,
	speedRatio: number
): number
	local zoneMult = Ballistics.GetZoneMultiplier(zone, ammo.HeadMult)
	local velocityScale = math.clamp(speedRatio, HitZones.MinVelocityDamageScale, 1)
	return math.max(1, math.floor(ammo.Damage * damageMultiplier * zoneMult * velocityScale + 0.5))
end

function BulletMath.CanBleed(zone: Types.HitZone): boolean
	return zone == "Thorax" or zone == "Stomach"
end

-- Случайное направление в конусе spreadDeg (равномерно по площади).
function BulletMath.SpreadDirection(unitDir: Vector3, spreadDeg: number, rng: Random?): Vector3
	if spreadDeg <= 0.01 then
		return unitDir
	end
	local a = if rng ~= nil then rng:NextNumber() else math.random()
	local b = if rng ~= nil then rng:NextNumber() else math.random()
	local angle = a * math.pi * 2
	local radius = math.sqrt(b) * math.rad(spreadDeg)
	return (CFrame.lookAt(Vector3.zero, unitDir) * CFrame.Angles(math.cos(angle) * radius, math.sin(angle) * radius, 0)).LookVector
end

return BulletMath
