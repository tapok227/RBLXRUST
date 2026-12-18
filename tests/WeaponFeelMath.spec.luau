--!nocheck
-- WeaponFeelMath: kick spring rises and returns, recoil pattern/noise, sway clamp, bob, ADS, remote shot audio, flinch.
return function(T)
	local M = T.h:require("ReplicatedStorage.Shared.WeaponFeelMath")
	local WeaponFeel = T.h:require("ReplicatedStorage.Shared.configs.WeaponFeel")
	local WeaponModels = T.h:require("ReplicatedStorage.Shared.configs.WeaponModels")
	local Weapons = T.h:require("ReplicatedStorage.Shared.configs.Weapons")
	local G = WeaponFeel.GLOBAL

	local function simulate(kick, seconds, rate, stiffness)
		local peak = 0
		local steps = math.floor(seconds * 60)
		for _ = 1, steps do
			M.StepKick(kick, rate, stiffness, 1 / 60)
			peak = math.max(peak, kick.X)
		end
		return peak
	end

	T.test("kick rises fast, then returns to zero", function()
		local kick = M.NewKick()
		M.AddKick(kick, 2, 0, 10, 10)
		M.StepKick(kick, 5.5, G.RecoilFollowStiffness, 0.05)
		T.truthy(kick.X > 0.8, "most of the kick within 50 ms")
		local peak = simulate(kick, 3, 5.5, G.RecoilFollowStiffness)
		T.truthy(peak <= 2.05, "no big overshoot")
		T.near(kick.X, 0, 1e-3, "returned")
		T.eq(kick.TargetX, 0)
	end)

	T.test("automatic burst climbs, clamps at max, and recovers", function()
		local rifle = Weapons.assault_rifle
		local feel = WeaponFeel.Get("assault_rifle")
		local kick = M.NewKick()
		local index, last = 0, -math.huge
		for shot = 1, 30 do
			local now = shot * rifle.Cooldown
			index = M.NextShotIndex(index, last, now, G.ShotIndexResetTime)
			last = now
			local p, y = M.RecoilImpulse(rifle.RecoilPitchDeg, rifle.RecoilYawPattern, index, 0, 0, 0)
			M.AddKick(kick, p, y, feel.RecoilMaxPitchDeg, feel.RecoilMaxYawDeg)
			local rate = M.RecoveryRate(rifle.RecoilRecoveryRate, rifle.Cooldown / 2, G.RecoilRecoveryDelay, G.FiringRecoveryFactor)
			for _ = 1, 7 do
				M.StepKick(kick, rate, G.RecoilFollowStiffness, rifle.Cooldown / 7)
			end
		end
		T.eq(index, 30, "continuous burst keeps counting")
		T.truthy(kick.X > rifle.RecoilPitchDeg * 2, "camera climbed during the burst")
		T.truthy(kick.TargetX <= feel.RecoilMaxPitchDeg, "clamped")
		T.eq(M.RecoveryRate(5, 1, G.RecoilRecoveryDelay, G.FiringRecoveryFactor), 5, "full rate after the burst")
		simulate(kick, 2, rifle.RecoilRecoveryRate, G.RecoilFollowStiffness)
		T.truthy(math.abs(kick.X) < 0.05, "returned after the burst")
	end)

	T.test("shot index resets after a pause; yaw pattern wraps; noise is bounded", function()
		T.eq(M.NextShotIndex(5, 1.0, 1.0 + G.ShotIndexResetTime + 0.01, G.ShotIndexResetTime), 1)
		T.eq(M.NextShotIndex(5, 1.0, 1.1, G.ShotIndexResetTime), 6)
		local pattern = { 0.3, -0.4 }
		local _, y1 = M.RecoilImpulse(1, pattern, 1, 0, 0, 0)
		local _, y3 = M.RecoilImpulse(1, pattern, 3, 0, 0, 0)
		T.eq(y1, y3)
		local p, y = M.RecoilImpulse(1, pattern, 2, 0.5, 1, -1)
		T.near(p, 1.25, 1e-9)
		T.near(y, -0.9, 1e-9)
		T.eq(select(2, M.RecoilImpulse(1, nil, 1, 0, 0, 0)), 0, "no pattern -> no yaw")
		T.truthy(M.RecoilImpulse(0.1, nil, 1, 1, -1, 0) >= 0, "pitch never negative")
	end)

	T.test("sway lags behind the mouse (Roblox signs: +yaw left, +pitch up) and is clamped", function()
		local p, y = M.SwayTarget(10, -5, 0.1, 6)
		T.near(y, 1, 1e-9, "mouse right -> barrel lags left")
		T.near(p, -0.5, 1e-9, "mouse up -> barrel lags down")
		local p2, y2 = M.SwayTarget(1000, -1000, 0.1, 6)
		T.eq(y2, 6)
		T.eq(p2, -6)
	end)

	T.test("bob: zero when standing, larger when sprinting", function()
		T.eq(M.BobAmplitude(0.05, 0, 16, 1), 0)
		local walk = M.BobAmplitude(0.05, 16, 16, 1)
		local sprint = M.BobAmplitude(0.05, 24, 16, G.SprintBobMultiplier)
		local ads = M.BobAmplitude(0.05, 16, 16, G.AdsBobMultiplier)
		T.near(walk, 0.05, 1e-9)
		T.truthy(sprint > walk and ads < walk)
		local phase = M.BobPhase(0, 16, G.BobFrequency, 0.1)
		T.truthy(phase > 0 and phase < 2 * math.pi)
		local x, yy = M.BobOffset(math.pi / 2, 0.1)
		T.near(x, 0.1, 1e-9)
		T.near(yy, 0, 1e-9)
	end)

	T.test("ADS alpha moves at 1/AdsTime and the sight lands on the camera axis", function()
		local a = M.StepAds(0, true, 0.2, 0.1)
		T.near(a, 0.5, 1e-9)
		T.eq(M.StepAds(a, true, 0.2, 1), 1)
		T.eq(M.StepAds(1, false, 0.2, 1), 0)
		T.eq(M.SmoothStep(0.5), 0.5)
		for id, spec in WeaponModels do
			local feel = WeaponFeel.Get(id)
			T.truthy(feel ~= nil, id .. " has feel")
			local offset = M.AdsOffset(spec.AimPoint, feel.AdsSightDistance)
			local sightInCamera = offset + spec.AimPoint
			T.near(sightInCamera.X, 0, 1e-6, id)
			T.near(sightInCamera.Y, 0, 1e-6, id)
			T.near(sightInCamera.Z, -feel.AdsSightDistance, 1e-6, id)
			T.truthy(feel.AdsFov < G.HipFov, id .. " ADS zooms in")
			T.eq(spec.Parts[1].Name, "Handle", id .. " first part is Handle")
		end
	end)

	T.test("remote shot: quieter, lower and later with distance; silent beyond max", function()
		local max = G.RemoteShotMaxDistance
		local vNear, pNear, dNear = M.RemoteShotAudio(10, max, G.RemoteFarPitch, G.SpeedOfSound)
		local vFar, pFar, dFar = M.RemoteShotAudio(600, max, G.RemoteFarPitch, G.SpeedOfSound)
		T.truthy(vNear > vFar and vFar > 0)
		T.truthy(pNear > pFar and pFar >= G.RemoteFarPitch)
		T.truthy(dFar > dNear)
		T.near(dFar, 600 / G.SpeedOfSound, 1e-9)
		T.eq(M.RemoteShotAudio(max + 1, max, G.RemoteFarPitch, G.SpeedOfSound), 0)
	end)

	T.test("flinch scales with damage, capped; heals and NaN give none", function()
		T.near(M.FlinchDeg(10, G.FlinchDegPerDamage, G.FlinchMaxDeg), 10 * G.FlinchDegPerDamage, 1e-9)
		T.eq(M.FlinchDeg(1000, G.FlinchDegPerDamage, G.FlinchMaxDeg), G.FlinchMaxDeg)
		T.eq(M.FlinchDeg(-5, 0.1, 4), 0)
		T.eq(M.FlinchDeg(0 / 0, 0.1, 4), 0)
	end)

	T.test("bow and launcher have no shot sound; firearms do", function()
		T.eq(WeaponFeel.Get("hunting_bow").ShotSoundId, nil)
		T.eq(WeaponFeel.Get("rocket_launcher").ShotSoundId, nil)
		T.truthy(WeaponFeel.Get("assault_rifle").ShotSoundId ~= nil)
		T.eq(WeaponFeel.Get("spear"), nil, "melee has no first-person view")
		for ammoId, source in WeaponFeel.AMMO_SOUND_SOURCE do
			T.truthy(WeaponFeel.Get(source).ShotSoundId ~= nil, ammoId)
		end
	end)
end
