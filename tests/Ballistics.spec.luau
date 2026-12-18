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
		T.eq(B.ClassifyHitZone(part("UpperTorso")), "Thorax")
		T.eq(B.ClassifyHitZone(part("Torso")), "Thorax")
		T.eq(B.ClassifyHitZone(part("HumanoidRootPart")), "Thorax")
		T.eq(B.ClassifyHitZone(part("LowerTorso")), "Stomach")
		T.eq(B.ClassifyHitZone(part("LeftUpperArm")), "Arms")
		T.eq(B.ClassifyHitZone(part("RightHand")), "Arms")
		T.eq(B.ClassifyHitZone(part("Left Arm")), "Arms")
		T.eq(B.ClassifyHitZone(part("RightUpperLeg")), "Legs")
		T.eq(B.ClassifyHitZone(part("LeftFoot")), "Legs")
		T.eq(B.ClassifyHitZone(part("Right Leg")), "Legs")
	end)

	T.test("zone multipliers come from HitZones config", function()
		local HZ = T.h:require("ReplicatedStorage.Shared.configs.HitZones")
		local _, head = B.ResolveHitZoneMultiplier(part("Head"), nil)
		T.near(head, HZ.DefaultHeadMult)
		local _, headCustom = B.ResolveHitZoneMultiplier(part("Head"), 2.5)
		T.near(headCustom, 2.5)
		for name, zone in { UpperTorso = "Thorax", LowerTorso = "Stomach", LeftHand = "Arms", LeftFoot = "Legs" } do
			local z, mult = B.ResolveHitZoneMultiplier(part(name), 2.5)
			T.eq(z, zone, name)
			T.near(mult, HZ.Multipliers[zone], 1e-9, name)
		end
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
		local HZ = T.h:require("ReplicatedStorage.Shared.configs.HitZones")
		local legDmg = B.ComputeFinalDamage(10, part("LeftLeg"), 100, 100, nil, 0.5, 0.5)
		T.eq(legDmg, math.floor(10 * HZ.Multipliers.Legs * 0.5 + 0.5))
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

	T.test("linear drag kinematics", function()
		local g = Vector3.new(0, -196.2, 0)
		local v0 = Vector3.new(1000, 0, 0)
		-- drag 0 == parabola
		local p0 = B.ComputePosition(Vector3.zero, v0, g, 0.5, 0)
		T.near(p0.X, 500, 1e-3)
		-- velocity decays as exp(-k t) horizontally; position integrates it
		local k = 0.5
		local vel = B.ComputeVelocity(v0, g, 1, k)
		T.near(vel.X, 1000 * math.exp(-0.5), 1e-3)
		local pos = B.ComputePosition(Vector3.zero, v0, g, 1, k)
		T.near(pos.X, 1000 * (1 - math.exp(-0.5)) / 0.5, 1e-3)
		T.truthy(pos.Y < 0 and pos.Y > -0.5 * 196.2, "drag slows the fall too")
		-- tiny drag converges to the parabola
		local pTiny = B.ComputePosition(Vector3.zero, v0, g, 0.3, 1e-9)
		T.near(pTiny.Y, -0.5 * 196.2 * 0.09, 1e-3)
	end)
end
