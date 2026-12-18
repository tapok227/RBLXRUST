--!nocheck
-- BulletMath: flight time / drop, ammo lifetime, damage per zone, pellets and spread.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3

return function(T)
	local M = T.h:require("ReplicatedStorage.Shared.BulletMath")
	local B = T.h:require("ReplicatedStorage.Shared.Ballistics")
	local Ammo = T.h:require("ReplicatedStorage.Shared.configs.Ammo")
	local Weapons = T.h:require("ReplicatedStorage.Shared.configs.Weapons")
	local HZ = T.h:require("ReplicatedStorage.Shared.configs.HitZones")
	local Types = T.h:require("ReplicatedStorage.Shared.Types")

	T.test("flight without drag is a parabola", function()
		local t, drop = M.EstimateFlight(1000, 200, 0, 150)
		T.near(t, 0.15, 1e-9)
		T.near(drop, 0.5 * 200 * 0.15 * 0.15, 1e-9)
	end)

	T.test("flight estimate matches simulated kinematics", function()
		local ammo = Ammo.pistol_ammo
		local g = M.AmmoGravity(ammo)
		local t, drop = M.EstimateFlight(ammo.MuzzleVelocity, g, ammo.Drag, 150)
		local pos = B.ComputePosition(Vector3.zero, Vector3.new(ammo.MuzzleVelocity, 0, 0), Vector3.new(0, -g, 0), t, ammo.Drag)
		T.near(pos.X, 150, 1e-3, "reaches distance")
		T.near(-pos.Y, drop, 1e-3, "drop (Vector3 is float32)")
	end)

	T.test("pistol drops noticeably, rifle is flatter and faster", function()
		local p, r = Ammo.pistol_ammo, Ammo.rifle_ammo
		local tp15 = M.EstimateFlight(p.MuzzleVelocity, M.AmmoGravity(p), p.Drag, 15)
		local tp, dp = M.EstimateFlight(p.MuzzleVelocity, M.AmmoGravity(p), p.Drag, 150)
		local tr, dr = M.EstimateFlight(r.MuzzleVelocity, M.AmmoGravity(r), r.Drag, 150)
		T.truthy(dp > 1.0, "pistol drop at 150 > 1 stud")
		T.truthy(dr < dp * 0.5, "rifle drop much smaller")
		T.truthy(tr < tp, "rifle arrives first")
		T.truthy(tp > tp15 * 9, "TOF grows with distance (drag)")
	end)

	T.test("unreachable distance under heavy drag", function()
		local t, drop = M.EstimateFlight(100, 196.2, 2, 60)
		T.eq(t, nil)
		T.eq(drop, nil)
	end)

	T.test("ammo lifetime covers MaxRange and is capped", function()
		for id, ammo in Ammo do
			local life = M.AmmoLifetime(ammo)
			local t = M.EstimateFlight(ammo.MuzzleVelocity, M.AmmoGravity(ammo), ammo.Drag, ammo.MaxRange)
			T.truthy(t ~= nil, id .. " reaches MaxRange")
			T.truthy(life >= t and life <= Types.MAX_PROJECTILE_LIFETIME, id)
		end
	end)

	T.test("damage per zone", function()
		local a = Ammo.rifle_ammo
		for zone, mult in HZ.Multipliers do
			local expectedMult = if zone == "Head" then a.HeadMult else mult
			T.eq(M.ComputeBulletDamage(a, 1, zone, 1), math.floor(a.Damage * expectedMult + 0.5), zone)
		end
		T.eq(M.ComputeBulletDamage(a, 1.25, "Thorax", 1), math.floor(a.Damage * 1.25 + 0.5), "weapon multiplier")
		local slow = M.ComputeBulletDamage(a, 1, "Thorax", 0.01)
		T.eq(slow, math.floor(a.Damage * HZ.MinVelocityDamageScale + 0.5), "velocity scale floor")
		T.eq(M.ComputeBulletDamage({ Damage = 0.1, HeadMult = nil }, 1, "Arms", 1), 1, "never below 1")
		T.truthy(M.CanBleed("Thorax") and M.CanBleed("Stomach"), "torso bleeds")
		T.falsy(M.CanBleed("Legs") or M.CanBleed("Head") or M.CanBleed("Arms"), "others do not")
	end)

	-- Цели дизайна (docs/BALANCE.md): 100 HP, попадание на 15 studs.
	T.test("design TTK targets", function()
		local function shots(weaponId, zone)
			local w = Weapons[weaponId]
			local a = Ammo[w.AmmoId]
			local t = M.EstimateFlight(a.MuzzleVelocity, M.AmmoGravity(a), a.Drag, 15)
			local ratio = math.exp(-a.Drag * t)
			return math.ceil(100 / M.ComputeBulletDamage(a, w.DamageMultiplier, zone, ratio))
		end
		T.eq(shots("assault_rifle", "Head"), 1, "AR head")
		T.eq(shots("semi_rifle", "Head"), 1, "SAR head")
		T.truthy(shots("assault_rifle", "Thorax") <= 3 and shots("semi_rifle", "Thorax") >= 2, "rifle thorax 2-3")
		T.truthy(shots("pipe_pistol", "Head") <= 2, "pistol head 1-2")
		local pt = shots("pipe_pistol", "Thorax")
		T.truthy(pt >= 4 and pt <= 5, "pistol thorax 4-5")
	end)

	T.test("pellet count is capped", function()
		T.eq(M.PelletCount({ Pellets = 50 }), Types.MAX_PELLETS_PER_SHOT)
		T.eq(M.PelletCount({}), 1)
		T.eq(M.PelletCount({ Pellets = 0 }), 1)
		T.eq(M.PelletCount(Ammo.shotgun_shell), Ammo.shotgun_shell.Pellets)
		T.truthy(Ammo.shotgun_shell.Pellets <= Types.MAX_PELLETS_PER_SHOT, "config within cap")
	end)

	T.test("spread stays inside the cone", function()
		local dir = Vector3.new(0, 0, -1)
		T.eq(M.SpreadDirection(dir, 0), dir)
		for _ = 1, 50 do
			local d = M.SpreadDirection(dir, 3.5)
			local angle = math.deg(math.acos(math.clamp(d:Dot(dir), -1, 1)))
			T.truthy(angle <= 3.5 + 1e-3, "inside cone")
			T.near(d.Magnitude, 1, 1e-4)
		end
	end)
end
