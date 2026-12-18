--!strict
-- Типы домена (реэкспортируются из Types/init.luau; импортируй через Shared.Types).

local InventoryTypes = require(script.Parent.Inventory)
type ItemId = InventoryTypes.ItemId

export type WeaponCategory = "Melee" | "Ranged"

export type HitZone = "Head" | "Thorax" | "Stomach" | "Arms" | "Legs"

export type WeaponConfig = {
	Category: WeaponCategory,
	Damage: number,
	MinDamage: number?,
	HeadshotMultiplier: number,
	Range: number,
	Cooldown: number,
	AmmoId: string?,
	ProjectileId: string?,
	DrawMinTime: number?,
	DrawFullTime: number?,
	RecoilPitchDeg: number?,
	RecoilYawPattern: { number }?,
	RecoilRecoveryRate: number?,
	BaseSpreadDeg: number?,
	MoveSpreadDeg: number?,
	AirSpreadDeg: number?,
	CrouchSpreadMultiplier: number?,
	MeleeConeHalfAngleDeg: number?,
	FalloffStartRatio: number?,
	MinFalloffMultiplier: number?,
	-- Огнестрел (AmmoId есть в configs/Ammo, ProjectileId нет): урон = патрон * DamageMultiplier; Damage/HeadshotMultiplier не используются.
	DamageMultiplier: number?,
	Automatic: boolean?,
	-- Магазин (огнестрел): ёмкость без патронника; быстрая перезарядка сохраняет патрон в патроннике (MagSize + 1).
	MagSize: number?,
	ReloadTime: number?, -- с; у ReloadPerRound — время на один патрон
	ReloadEmptyTime: number?, -- с; пустое оружие (у ReloadPerRound — первый патрон + досыл)
	ReloadPerRound: boolean?, -- трубчатый магазин: по одному патрону, ёмкость = MagSize
	SprintToFireDelay: number?, -- с после спринта, когда сервер ещё не принимает выстрел
	BleedChance: number?, -- 0..1, стрелы: попадание в грудь/живот (у пуль — в configs/Ammo)
}

export type AmmoConfig = {
	MuzzleVelocity: number, -- studs/s
	GravityScale: number, -- x Types.BULLET_BASE_GRAVITY
	Drag: number, -- 1/s: dv/dt = g - Drag * v
	Damage: number,
	HeadMult: number?,
	BleedChance: number, -- 0..1, попадание в грудь/живот
	MaxRange: number,
	StructureDamage: number,
	Pellets: number?,
	PelletSpreadDeg: number?,
}

export type LootDropEntry = {
	Id: string,
	Weight: number,
	MinCount: number,
	MaxCount: number,
}

export type LootTableConfig = {
	Rolls: number,
	RespawnTime: number,
	Items: { LootDropEntry },
}

export type WorldEventPayload = {
	EventType: string,
	Title: string,
	Position: Vector3,
	Duration: number,
}

export type ExtractionState = {
	Active: boolean,
	ZoneName: string,
	TimeLeft: number,
	TotalTime: number,
	StatusText: string?,
}

export type ExplosiveConfig = {
	StructureDamage: number,
	PlayerDamage: number,
	Radius: number,
	FuseTime: number,
}

export type ProjectileConfig = {
	Id: string,
	ImpactKind: ("Explosive" | "Direct" | "Emp" | "Smoke")?,
	Speed: number,
	MinSpeed: number?,
	MaxSpeed: number?,
	Gravity: number,
	MaxLifetime: number,
	BlastRadius: number,
	StructureDamage: number,
	PlayerDamage: number,
	Damage: number?,
	MinDamage: number?,
	HeadshotMultiplier: number?,
	MinFalloffMultiplier: number,
	EffectDuration: number?,
}

export type ExplosionParams = {
	Origin: Vector3,
	Radius: number,
	StructureDamage: number,
	PlayerDamage: number,
	Attacker: Player?,
	SourceId: string?,
	ProjectileId: string?,
	ExcludeInstances: { Instance }?,
	MinFalloffMultiplier: number?,
}

export type ExplosionResult = {
	DamagedStructures: number,
	DestroyedStructures: number,
	DamagedHumanoids: number,
	OccludedStructures: number,
	OccludedHumanoids: number,
}

export type NPCKind = "Guard" | "Animal"

export type NPCBehavior = "RangedHostile" | "MeleeHostile" | "PassiveFlee"

export type NPCState = "Patrol" | "Alert" | "Combat" | "Chase" | "Flee" | "Return"

export type NPCConfig = {
	Id: string,
	DisplayName: string,
	Kind: NPCKind,
	Behavior: NPCBehavior,
	MaxHealth: number,
	WalkSpeed: number,
	RunSpeed: number,
	DetectionRadius: number,
	ChaseRadius: number,
	AttackRange: number,
	Damage: number,
	AttackCooldown: number,
	BurstCount: number?,
	BurstInterval: number?,
	SpreadDeg: number?,
	ProjectileSpeed: number?,
	ProjectileGravity: number?,
	ReactionDelayMin: number?,
	ReactionDelayMax: number?,
	FirstShotSpreadMultiplier: number?,
	MagazineSize: number?,
	ReloadDuration: number?,
	BleedDuration: number?,
	BleedDps: number?,
	DefaultPatrolRadius: number,
	DefaultRespawnTime: number,
	LootTableId: string,
	PrimaryColor: Color3,
	SecondaryColor: Color3,
	AccentColor: Color3,
	Scale: number,
}

export type BallisticShotRequest = {
	Origin: Vector3,
	Direction: Vector3,
	ChargeRatio: number?,
	WeaponId: ItemId?,
	ClientTime: number?,
	ClientTimestamp: number?,
	TargetInstance: Instance?,
}

export type BallisticHitResult = {
	Hit: boolean,
	HitPosition: Vector3?,
	HitNormal: Vector3?,
	HitZone: HitZone?,
	TargetUserId: number?,
	TargetUid: string?,
	DamageDealt: number,
	Distance: number,
}

export type ExplosionRequest = {
	TargetUid: string,
	HitPosition: Vector3,
	ExplosiveId: ItemId?,
}

return {}
