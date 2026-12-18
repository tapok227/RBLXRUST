--!nocheck
-- MagazineMath: capacity with chamber, reload plans (tactical / empty / per-round), sanitizing, fill levels, unload.
return function(T)
	local M = T.h:require("ReplicatedStorage.Shared.MagazineMath")
	local Weapons = T.h:require("ReplicatedStorage.Shared.configs.Weapons")

	local rifle = Weapons.assault_rifle
	local shotgun = Weapons.pump_shotgun

	T.test("firearms with MagSize are magazine weapons; bow, rockets and melee are not", function()
		for _, id in { "pipe_pistol", "semi_rifle", "assault_rifle", "pump_shotgun" } do
			T.truthy(M.IsMagazineWeapon(Weapons[id]), id)
			local w = Weapons[id]
			T.truthy(w.ReloadTime > 0 and w.ReloadEmptyTime >= w.ReloadTime, id .. " reload times")
			T.truthy((w.SprintToFireDelay or 0) > 0, id .. " sprint-to-fire delay")
		end
		for _, id in { "hunting_bow", "rocket_launcher", "spear", "FISTS" } do
			T.falsy(M.IsMagazineWeapon(Weapons[id]), id)
		end
		T.falsy(M.IsMagazineWeapon(nil))
	end)

	T.test("empty reload fills to MagSize and takes ReloadEmptyTime", function()
		local load, duration = M.PlanReload(rifle, 0, 100)
		T.eq(load, rifle.MagSize)
		T.eq(duration, rifle.ReloadEmptyTime)
	end)

	T.test("tactical reload keeps a round chambered: MagSize + 1, ReloadTime", function()
		local load, duration = M.PlanReload(rifle, 5, 100)
		T.eq(5 + load, rifle.MagSize + 1)
		T.eq(duration, rifle.ReloadTime)
		T.eq(M.PlanReload(rifle, rifle.MagSize + 1, 100), 0, "already full with chamber")
		T.eq(M.PlanReload(rifle, rifle.MagSize, 100), 1, "full mag still tops up the chamber")
	end)

	T.test("reload is limited by ammo in inventory", function()
		T.eq(M.PlanReload(rifle, 0, 7), 7)
		local load, duration = M.PlanReload(rifle, 3, 0)
		T.eq(load, 0)
		T.eq(duration, 0)
		T.eq(M.PlanReload(rifle, 0, 7.9), 7, "fractional counts floor")
	end)

	T.test("per-round reload loads one shell; first shell from empty takes ReloadEmptyTime; no chamber bonus", function()
		local load, duration = M.PlanReload(shotgun, 0, 20)
		T.eq(load, 1)
		T.eq(duration, shotgun.ReloadEmptyTime)
		load, duration = M.PlanReload(shotgun, 2, 20)
		T.eq(load, 1)
		T.eq(duration, shotgun.ReloadTime)
		T.eq(M.PlanReload(shotgun, shotgun.MagSize, 20), 0, "tube full")
		T.eq(M.MaxRounds(shotgun), shotgun.MagSize)
	end)

	T.test("sanitize clamps garbage and saved values to [0, MaxRounds]", function()
		T.eq(M.SanitizeRounds(nil, rifle), 0)
		T.eq(M.SanitizeRounds("30", rifle), 0)
		T.eq(M.SanitizeRounds(0 / 0, rifle), 0)
		T.eq(M.SanitizeRounds(math.huge, rifle), 0)
		T.eq(M.SanitizeRounds(-4, rifle), 0)
		T.eq(M.SanitizeRounds(12.7, rifle), 12)
		T.eq(M.SanitizeRounds(999, rifle), rifle.MagSize + 1)
	end)

	T.test("fill level is approximate", function()
		T.eq(M.FillLevel(rifle, 0), "Empty")
		T.eq(M.FillLevel(rifle, rifle.MagSize + 1), "Full")
		T.eq(M.FillLevel(rifle, rifle.MagSize), "Full")
		T.eq(M.FillLevel(rifle, 25), "Almost")
		T.eq(M.FillLevel(rifle, 15), "Half")
		T.eq(M.FillLevel(rifle, 3), "Low")
	end)

	T.test("unloading a weapon slot returns its rounds as ammo; other items return nothing", function()
		local ammoId, rounds = M.UnloadSlot({ Id = "assault_rifle", Count = 1, Mag = 17 })
		T.eq(ammoId, "rifle_ammo")
		T.eq(rounds, 17)
		ammoId, rounds = M.UnloadSlot({ Id = "assault_rifle", Count = 1, Mag = 500 })
		T.eq(rounds, rifle.MagSize + 1, "clamped: never more than fits")
		ammoId, rounds = M.UnloadSlot({ Id = "pistol_ammo", Count = 30, Mag = 5 })
		T.eq(ammoId, nil)
		T.eq(rounds, 0)
	end)
end
