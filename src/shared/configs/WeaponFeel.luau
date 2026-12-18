--!strict
-- «Ощущение» оружия на клиенте (COMBAT_PLAN, Фаза 3): первое лицо, ADS, sway/bob, отдача камеры, вспышка, звук.
-- Только визуал/камера: урон, разброс сервера и темп стрельбы — в configs/Weapons и configs/Ammo.
-- Оружие с записью здесь включает принудительный вид от первого лица и viewmodel (`Controllers/Combat/FirstPerson`).
-- Углы — в градусах, расстояния — в studs. `WeaponFeel.Get(id)` = запись поверх DEFAULT.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Frozen = require(ReplicatedStorage.Shared.Frozen)

-- Звуки — только из фиксированного реестра проекта (новых asset id нет); выстрел = взрыв на высокой скорости.
local SHOT_SOUND = "rbxasset://sounds/impact_explosion_03.mp3"

export type FeelConfig = {
	HipOffset: Vector3, -- положение рукояти viewmodel от камеры (от бедра)
	HipRotationDeg: Vector3, -- поворот от бедра (pitch, yaw, roll); при ADS уходит в 0
	AdsSightDistance: number, -- расстояние от камеры до мушки при ADS
	AdsFov: number,
	AdsTime: number, -- секунды до полного прицеливания
	AdsSpreadMultiplier: number, -- клиентский разброс при полном ADS
	AdsSensitivity: number, -- множитель мыши при полном ADS
	SwayPerPixelDeg: number, -- инерция: градусов поворота viewmodel на пиксель движения мыши
	SwayMaxDeg: number,
	BobAmount: number, -- амплитуда покачивания viewmodel при ходьбе (BASE_WALK_SPEED)
	KickBack: number, -- откат viewmodel назад за выстрел
	KickUpDeg: number, -- подброс viewmodel вверх за выстрел
	RecoilNoiseDeg: number, -- случайная добавка к отдаче камеры (yaw; pitch — половина)
	RecoilMaxPitchDeg: number,
	RecoilMaxYawDeg: number,
	ShotSoundId: string?, -- nil — без звука выстрела (лук)
	ShotVolume: number,
	ShotPitch: number,
	FlashSize: number, -- 0 — без вспышки
	FlashBrightness: number,
	FlashRange: number,
}

export type GlobalFeel = {
	HipFov: number,
	RecoilFollowStiffness: number, -- пружина «камера догоняет отдачу» (резкий подброс)
	RecoilScale: number, -- RecoilPitchDeg/RecoilYawPattern из configs/Weapons x это = градусы камеры за выстрел
	RecoilRecoveryDelay: number, -- пока выстрелы чаще этого, возврат отдачи замедлен (очередь «уводит» вверх)
	FiringRecoveryFactor: number, -- множитель RecoilRecoveryRate во время очереди
	KickStiffness: number,
	KickRecoveryRate: number, -- возврат viewmodel после выстрела, 1/с
	SwayStiffness: number,
	BobFrequency: number, -- радиан фазы на stud пройденного пути
	SprintBobMultiplier: number,
	CrouchBobMultiplier: number,
	AdsBobMultiplier: number, -- при полном ADS
	AdsSwayMultiplier: number,
	HeadBobAmount: number, -- камера, studs: слабее viewmodel, без крена
	ShotIndexResetTime: number, -- пауза, после которой паттерн отдачи начинается заново
	FlinchDegPerDamage: number,
	FlinchMaxDeg: number,
	FlinchRecoveryRate: number,
	FlashTime: number,
	SprintPoseDeg: Vector3, -- поворот viewmodel в спринте (pitch, yaw, roll)
	SprintPoseOffset: Vector3,
	ReloadPoseDeg: Vector3,
	ReloadPoseOffset: Vector3,
	PoseSpeed: number, -- скорость перехода в позы спринта/перезарядки, 1/с
	RemoteShotMaxDistance: number, -- дальше чужой выстрел не слышен
	SpeedOfSound: number, -- studs/с: задержка звука чужого выстрела
	RemoteFarPitch: number, -- высота хвоста на предельной дистанции (x ShotPitch)
	RemoteShotDedupe: number, -- секунд: дробь — один звук на выстрел
}

local DEFAULT: FeelConfig = Frozen.of({
	HipOffset = Vector3.new(0.75, -0.8, -1.5),
	HipRotationDeg = Vector3.zero,
	AdsSightDistance = 2.4,
	AdsFov = 55,
	AdsTime = 0.22,
	AdsSpreadMultiplier = 0.45,
	AdsSensitivity = 0.7,
	SwayPerPixelDeg = 0.12,
	SwayMaxDeg = 6,
	BobAmount = 0.05,
	KickBack = 0.22,
	KickUpDeg = 4,
	RecoilNoiseDeg = 0.25,
	RecoilMaxPitchDeg = 14,
	RecoilMaxYawDeg = 6,
	ShotSoundId = SHOT_SOUND,
	ShotVolume = 0.55,
	ShotPitch = 1.9,
	FlashSize = 0.45,
	FlashBrightness = 6,
	FlashRange = 14,
} :: FeelConfig)

local GLOBAL: GlobalFeel = Frozen.of({
	HipFov = 70,
	RecoilFollowStiffness = 3000,
	RecoilScale = 1.5,
	RecoilRecoveryDelay = 0.2,
	FiringRecoveryFactor = 0.25,
	KickStiffness = 900,
	KickRecoveryRate = 14,
	SwayStiffness = 140,
	BobFrequency = 0.9,
	SprintBobMultiplier = 1.7,
	CrouchBobMultiplier = 0.55,
	AdsBobMultiplier = 0.2,
	AdsSwayMultiplier = 0.35,
	HeadBobAmount = 0.035,
	ShotIndexResetTime = 0.45,
	FlinchDegPerDamage = 0.2,
	FlinchMaxDeg = 5,
	FlinchRecoveryRate = 6,
	FlashTime = 0.05,
	SprintPoseDeg = Vector3.new(-22, 38, 8),
	SprintPoseOffset = Vector3.new(-0.15, -0.25, 0.1),
	ReloadPoseDeg = Vector3.new(-28, 8, 24),
	ReloadPoseOffset = Vector3.new(-0.1, -0.35, 0.05),
	PoseSpeed = 9,
	RemoteShotMaxDistance = 900,
	SpeedOfSound = 1150,
	RemoteFarPitch = 0.7,
	RemoteShotDedupe = 0.05,
} :: GlobalFeel)

-- Только отличия от DEFAULT.
local OVERRIDES: { [string]: { [string]: any } } = {
	pipe_pistol = {
		HipOffset = Vector3.new(0.6, -0.7, -1.7),
		AdsSightDistance = 2.0,
		AdsFov = 62,
		AdsTime = 0.16,
		KickBack = 0.18,
		KickUpDeg = 7,
		ShotVolume = 0.45,
		ShotPitch = 2.3,
		FlashSize = 0.35,
	},
	semi_rifle = {
		AdsSightDistance = 3.1,
		AdsFov = 50,
		AdsTime = 0.26,
		KickBack = 0.26,
		KickUpDeg = 4.5,
		ShotVolume = 0.65,
		ShotPitch = 1.7,
	},
	assault_rifle = {
		AdsSightDistance = 1.9,
		AdsFov = 52,
		AdsTime = 0.24,
		KickBack = 0.16,
		KickUpDeg = 2.5,
		RecoilNoiseDeg = 0.3,
		ShotVolume = 0.55,
		ShotPitch = 2.0,
	},
	pump_shotgun = {
		AdsSightDistance = 3.0,
		AdsFov = 58,
		AdsTime = 0.25,
		KickBack = 0.38,
		KickUpDeg = 9,
		RecoilNoiseDeg = 0.4,
		ShotVolume = 0.8,
		ShotPitch = 1.35,
		FlashSize = 0.65,
		FlashBrightness = 8,
	},
	hunting_bow = {
		HipOffset = Vector3.new(0.9, -0.45, -2.2),
		HipRotationDeg = Vector3.new(0, 0, -25), -- справа, верх наклонён вправо: центр обзора свободен
		AdsSightDistance = 1.8,
		AdsFov = 60,
		AdsTime = 0.3,
		KickBack = 0.1,
		KickUpDeg = 1.5,
		RecoilNoiseDeg = 0,
		ShotSoundId = false, -- false = nil после слияния (лук без звука выстрела)
		FlashSize = 0,
	},
	rocket_launcher = {
		HipOffset = Vector3.new(0.7, -0.75, -1.2),
		AdsSightDistance = 2.2,
		AdsFov = 58,
		AdsTime = 0.35,
		KickBack = 0.45,
		KickUpDeg = 6,
		ShotSoundId = false, -- у ракеты свой звук (ProjectileVfx)
		FlashSize = 0.8,
	},
}

-- Чужой огнестрел слышен по патрону из ProjectileSpawn: патрон -> запись, чей звук играть.
local AMMO_SOUND_SOURCE: { [string]: string } = Frozen.of({
	pistol_ammo = "pipe_pistol",
	rifle_ammo = "assault_rifle",
	shotgun_shell = "pump_shotgun",
} :: { [string]: string })

local merged: { [string]: FeelConfig } = {}
for id, override in OVERRIDES do
	local entry: { [string]: any } = table.clone(DEFAULT :: any)
	for key, value in override do
		entry[key] = if value == false then nil else value
	end
	merged[id] = table.freeze(entry) :: any
end
table.freeze(merged)

local WeaponFeel = {}

WeaponFeel.DEFAULT = DEFAULT
WeaponFeel.GLOBAL = GLOBAL
WeaponFeel.AMMO_SOUND_SOURCE = AMMO_SOUND_SOURCE

-- nil — у оружия нет вида от первого лица (кулаки, ближний бой, гранаты).
function WeaponFeel.Get(weaponId: string): FeelConfig?
	return merged[weaponId]
end

return table.freeze(WeaponFeel)
