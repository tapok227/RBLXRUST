--!nocheck
-- Ballistics: pure damage maths and kinematics (no raycasts).
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3
local Instance = roblox.Instance

local function part(name: string)
	local p = Instance.new("Part")
	p.Name = name
	return p
end

return function(T)
	local B = T.h:require("ReplicatedStorage.Shared.Ballistics")

	T.test("hit zones by part name", function()
		T.eq(B.ClassifyHitZone(part("Head")), "Head")
		T.eq(B.ClassifyHitZone(part("Helmet")), "Head")
		T.eq(B.ClassifyHitZone(part("UpperTorso")), "Torso")
		T.eq(B.ClassifyHitZone(part("HumanoidRootPart")), "Torso")
		T.eq(B.ClassifyHitZone(part("LeftHand")), "Limb")
	end)

	T.test("zone multipliers", function()
		local _, head = B.ResolveHitZoneMultiplier(part("Head"), nil)
		T.near(head, 1.8)
		local _, headCustom = B.ResolveHitZoneMultiplier(part("Head"), 2.5)
		T.near(headCustom, 2.5)
		local _, torso = B.ResolveHitZoneMultiplier(part("Torso"), 2.5)
		T.near(torso, 1.0)
		local _, limb = B.ResolveHitZoneMultiplier(part("LeftFoot"), 2.5)
		T.near(limb, 0.75)
	end)

	T.test("distance falloff", function()
		T.near(B.ComputeDistanceFalloff(10, 100, 0.5, 0.4), 1.0, 1e-9, "before start")
		T.near(B.ComputeDistanceFalloff(50, 100, 0.5, 0.4), 1.0, 1e-9, "at start")
		T.near(B.ComputeDistanceFalloff(75, 100, 0.5, 0.4), 0.7, 1e-9, "halfway")
		T.near(B.ComputeDistanceFalloff(100, 100, 0.5, 0.4), 0.4, 1e-9, "at max range")
		T.near(B.ComputeDistanceFalloff(500, 100, 0.5, 0.4), 0.4, 1e-9, "beyond range clamps")
		T.near(B.ComputeDistanceFalloff(90, 100, 0.5, nil), 1.0, 1e-9, "no falloff by default")
		T.near(B.ComputeDistanceFalloff(90, 0, 0.5, 0.4), 1.0, 1e-9, "zero range")
		T.near(B.ComputeDistanceFalloff(100, 100, 0.5, 0.0), 0.05, 1e-9, "min multiplier floor 0.05")
	end)

	T.test("final damage rounds and never drops below 1", function()
		local dmg, zone = B.ComputeFinalDamage(40, part("Head"), 10, 100, 2.0, 0.5, 0.5)
		T.eq(zone, "Head")
		T.eq(dmg, 80)
		local limbDmg = B.ComputeFinalDamage(10, part("LeftLeg"), 100, 100, nil, 0.5, 0.5)
		T.eq(limbDmg, 4) -- 10 * 0.75 * 0.5 = 3.75 -> 4
		local tiny = B.ComputeFinalDamage(0.1, part("LeftLeg"), 0, 100)
		T.eq(tiny, 1)
	end)

	T.test("projectile kinematics", function()
		local g = Vector3.new(0, -10, 0)
		local pos = B.ComputePosition(Vector3.new(0, 5, 0), Vector3.new(10, 10, 0), g, 2)
		T.near(pos.X, 20)
		T.near(pos.Y, 5 + 20 - 20)
		local vel = B.ComputeVelocity(Vector3.new(10, 10, 0), g, 2)
		T.near(vel.Y, -10)
		local cf = B.ComputeCFrame(Vector3.zero, Vector3.new(0, 0, -5))
		T.near(cf.LookVector.Z, -1, 1e-6)
		local still = B.ComputeCFrame(Vector3.new(1, 2, 3), Vector3.zero)
		T.near(still.Position.Y, 2)
	end)
end
