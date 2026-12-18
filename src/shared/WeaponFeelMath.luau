--!strict
-- Чистая математика «ощущения» оружия (COMBAT_PLAN, Фаза 3): пружины, отдача, sway, bob, ADS, звук по дистанции.
-- Без Roblox-рантайма (тест: tests/WeaponFeelMath.spec.luau). Углы в градусах, если не сказано иное.

local MAX_SUBSTEP = 1 / 120

-- Импульс с возвратом: Target получает толчки и затухает к 0 (Rate, 1/с), Value догоняет Target пружиной.
-- Так камера резко уходит вверх (пружина жёсткая) и плавно возвращается (затухание Target).
export type Kick = {
	TargetX: number,
	TargetY: number,
	X: number,
	Y: number,
	VelX: number,
	VelY: number,
}

local WeaponFeelMath = {}

function WeaponFeelMath.NewKick(): Kick
	return { TargetX = 0, TargetY = 0, X = 0, Y = 0, VelX = 0, VelY = 0 }
end

-- Критически задемпфированная пружина (полушаговый Эйлер с подшагами — устойчиво при больших dt).
function WeaponFeelMath.StepSpring(
	pos: number,
	vel: number,
	target: number,
	stiffness: number,
	dt: number
): (number, number)
	local damping = 2 * math.sqrt(stiffness)
	local remaining = math.max(0, dt)
	while remaining > 1e-6 do
		local h = math.min(remaining, MAX_SUBSTEP)
		local accel = (target - pos) * stiffness - vel * damping
		vel += accel * h
		pos += vel * h
		remaining -= h
	end
	return pos, vel
end

function WeaponFeelMath.Decay(value: number, rate: number, dt: number): number
	return value * math.exp(-math.max(0, rate) * math.max(0, dt))
end

-- Толчок с ограничением суммы (|Target| <= max по каждой оси).
function WeaponFeelMath.AddKick(kick: Kick, x: number, y: number, maxX: number, maxY: number)
	kick.TargetX = math.clamp(kick.TargetX + x, -maxX, maxX)
	kick.TargetY = math.clamp(kick.TargetY + y, -maxY, maxY)
end

function WeaponFeelMath.StepKick(kick: Kick, recoveryRate: number, stiffness: number, dt: number)
	kick.TargetX = WeaponFeelMath.Decay(kick.TargetX, recoveryRate, dt)
	kick.TargetY = WeaponFeelMath.Decay(kick.TargetY, recoveryRate, dt)
	kick.X, kick.VelX = WeaponFeelMath.StepSpring(kick.X, kick.VelX, kick.TargetX, stiffness, dt)
	kick.Y, kick.VelY = WeaponFeelMath.StepSpring(kick.Y, kick.VelY, kick.TargetY, stiffness, dt)
	if math.abs(kick.TargetX) < 1e-4 and math.abs(kick.X) < 1e-4 and math.abs(kick.VelX) < 1e-3 then
		kick.TargetX, kick.X, kick.VelX = 0, 0, 0
	end
	if math.abs(kick.TargetY) < 1e-4 and math.abs(kick.Y) < 1e-4 and math.abs(kick.VelY) < 1e-3 then
		kick.TargetY, kick.Y, kick.VelY = 0, 0, 0
	end
end

function WeaponFeelMath.ResetKick(kick: Kick)
	kick.TargetX, kick.TargetY, kick.X, kick.Y, kick.VelX, kick.VelY = 0, 0, 0, 0, 0, 0
end

-- Номер выстрела в очереди: пауза дольше resetAfter начинает паттерн заново.
function WeaponFeelMath.NextShotIndex(index: number, lastShotAt: number, now: number, resetAfter: number): number
	if now - lastShotAt > resetAfter then
		return 1
	end
	return index + 1
end

-- Скорость возврата отдачи: во время очереди (с последнего выстрела < delay) — x firingFactor.
function WeaponFeelMath.RecoveryRate(
	baseRate: number,
	sinceLastShot: number,
	delay: number,
	firingFactor: number
): number
	if sinceLastShot < delay then
		return baseRate * firingFactor
	end
	return baseRate
end

-- Отдача камеры за выстрел: pitch вверх, yaw по паттерну (по кругу) + шум. noiseA/noiseB в [-1, 1].
function WeaponFeelMath.RecoilImpulse(
	pitchDeg: number,
	yawPattern: { number }?,
	shotIndex: number,
	noiseDeg: number,
	noiseA: number,
	noiseB: number
): (number, number)
	local yaw = 0
	if yawPattern ~= nil and #yawPattern > 0 then
		yaw = yawPattern[((math.max(1, shotIndex) - 1) % #yawPattern) + 1]
	end
	local pitch = math.max(0, pitchDeg + noiseDeg * 0.5 * noiseA)
	return pitch, yaw + noiseDeg * noiseB
end

-- Инерция: оружие отстаёт от поворота камеры. Знаки Roblox: +pitch — ствол вверх, +yaw — влево.
-- Мышь вправо (dx > 0) — камера вправо, ствол отстаёт влево (+yaw); мышь вниз (dy > 0) — ствол отстаёт вверх.
function WeaponFeelMath.SwayTarget(
	mouseDeltaX: number,
	mouseDeltaY: number,
	perPixelDeg: number,
	maxDeg: number
): (number, number)
	local pitch = math.clamp(mouseDeltaY * perPixelDeg, -maxDeg, maxDeg)
	local yaw = math.clamp(mouseDeltaX * perPixelDeg, -maxDeg, maxDeg)
	return pitch, yaw
end

-- Фаза шага растёт с пройденным путём; восьмёрка: X = sin(φ), Y = sin(2φ)/2.
function WeaponFeelMath.BobPhase(phase: number, horizSpeed: number, frequency: number, dt: number): number
	return (phase + math.max(0, horizSpeed) * frequency * dt) % (2 * math.pi)
end

function WeaponFeelMath.BobOffset(phase: number, amplitude: number): (number, number)
	return math.sin(phase) * amplitude, math.sin(phase * 2) * amplitude * 0.5
end

-- Амплитуда покачивания: от скорости (относительно базовой), спринт/присед/ADS.
function WeaponFeelMath.BobAmplitude(base: number, horizSpeed: number, walkSpeed: number, multiplier: number): number
	if walkSpeed <= 0 or horizSpeed <= 0.5 then
		return 0
	end
	return base * math.clamp(horizSpeed / walkSpeed, 0, 1.6) * multiplier
end

function WeaponFeelMath.Lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Плавный ход ADS: alpha движется к цели со скоростью 1/adsTime; на выходе — сглаженное значение.
function WeaponFeelMath.StepAds(alpha: number, aiming: boolean, adsTime: number, dt: number): number
	local step = dt / math.max(0.01, adsTime)
	return math.clamp(alpha + (if aiming then step else -step), 0, 1)
end

function WeaponFeelMath.SmoothStep(t: number): number
	local x = math.clamp(t, 0, 1)
	return x * x * (3 - 2 * x)
end

-- Смещение рукояти при ADS: мушка (aimPoint в координатах модели) встаёт на ось камеры на расстоянии distance.
function WeaponFeelMath.AdsOffset(aimPoint: Vector3, distance: number): Vector3
	return Vector3.new(-aimPoint.X, -aimPoint.Y, -distance - aimPoint.Z)
end

-- Чужой выстрел: громкость падает к нулю на maxDistance, тон ниже вдали («хвост»), задержка — скорость звука.
function WeaponFeelMath.RemoteShotAudio(
	distance: number,
	maxDistance: number,
	farPitch: number,
	speedOfSound: number
): (number, number, number)
	if maxDistance <= 0 or distance >= maxDistance then
		return 0, farPitch, 0
	end
	local t = math.clamp(distance / maxDistance, 0, 1)
	local volume = (1 - t) ^ 1.6
	local pitch = WeaponFeelMath.Lerp(1, farPitch, math.sqrt(t))
	local delay = if speedOfSound > 0 then math.max(0, distance) / speedOfSound else 0
	return volume, pitch, delay
end

-- Дрожь при уроне: градусы, пропорционально урону, с потолком; 0 для лечения/нуля.
function WeaponFeelMath.FlinchDeg(damage: number, perDamage: number, maxDeg: number): number
	if damage ~= damage or damage <= 0 then
		return 0
	end
	return math.min(maxDeg, damage * perDamage)
end

return table.freeze(WeaponFeelMath)
