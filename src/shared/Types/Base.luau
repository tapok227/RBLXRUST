--!strict
-- Типы домена (реэкспортируются из Types/init.luau; импортируй через Shared.Types).

local InventoryTypes = require(script.Parent.Inventory)
type Inventory = InventoryTypes.Inventory
type Slot = InventoryTypes.Slot

export type BuildPieceType =
	"foundation"
	| "triangle_foundation"
	| "wall"
	| "doorway"
	| "window_wall"
	| "roof"
	| "triangle_floor"
	| "square_stairs"
	| "triangle_stairs"
	| "storage_box"
	| "tool_cupboard"
	| "workbench_1"
	| "workbench_2"
	| "workbench_3"
	| "research_table"
	| "assault_ladder"
	| "barricade"
	| "floor_spikes"
	| "landmine"
	| "shotgun_trap"
	| "auto_turret"
	| "hbhf_sensor"
	| "smart_door"
	| "half_wall"
	| "quarter_wall"
	| "sloped_roof"
	| "floor"
	| "TriangleFoundation"
	| "WindowWall"
	| "TriangleFloor"
	| "SquareStairs"
	| "TriangleStairs"

export type BuildTier = "wood" | "stone" | "metal" | "armored"

export type ModuleType = BuildPieceType

export type BuildingTier = BuildTier

export type BuildPieceCategory = "Foundation" | "Floor" | "Wall" | "Stairs" | "Deployable"

export type BuildPieceShape = "Square" | "Triangle" | "Edge" | "Deployable"

export type BuildSocketKind = "Edge" | "Top" | "Center" | "WallTop"

export type BuildSocketDef = {
	Id: string,
	Kind: BuildSocketKind,
	LocalCFrame: CFrame,
}

export type BuildOverlapBox = {
	CFrame: CFrame,
	Size: Vector3,
	IsWedge: boolean?,
}

export type DefenseMountSurface = "Floor" | "Wall" | "Ceiling"

export type DefenseAllowedMount = "Floor" | "WallOrCeiling" | "Doorway"

export type DefenseConfig = {
	Id: BuildPieceType,
	Name: string,
	CapacityCost: number,
	AllowedMount: DefenseAllowedMount,
	BaseHp: number,
	Range: number,
	ConeHalfAngleDeg: number?,
	LockOnDuration: number?,
	Cooldown: number,
	BurstCount: number?,
	BurstInterval: number?,
	PelletCount: number?,
	SpreadDeg: number?,
	Damage: number,
	SlowMultiplier: number?,
	SlowDuration: number?,
	SelfDamageOnTrigger: number?,
	ExplosionRadius: number?,
	ExplosionStructureDamage: number?,
	ExplosionPlayerDamage: number?,
	AmmoId: string?,
	AmmoSlots: number?,
	ProjectileSpeed: number?,
	ProjectileGravity: number?,
	SignalRadius: number?,
	OpenDuration: number?,
}

export type DefenseUiState = {
	Uid: string,
	PieceType: BuildPieceType,
	Name: string,
	Hp: number,
	MaxHp: number,
	AmmoId: string,
	AmmoCount: number,
	AmmoSlots: number,
	Slots: Inventory,
	DefenseUsed: number,
	DefenseMax: number,
}

export type SavedBuildPiece = {
	Uid: string,
	PieceType: BuildPieceType,
	Tier: BuildTier,
	PosX: number,
	PosY: number,
	PosZ: number,
	RotY: number,
	ParentUid: string?,
	AnchorUid: string?,
	SocketId: string?,
	MountSurface: DefenseMountSurface?,
	Hp: number,
	LastDamagedAt: number?,
	Storage: { [string]: Slot }?,
	HasCodeLock: boolean?,
	IsDoorOpen: boolean?,
	LinkedHbhfSensor: boolean?,
	HasDoor: boolean?,
	GridX: number?,
	GridY: number?,
	GridZ: number?,
}

export type BaseTier = number

export type ToolCupboardStatus = "Protected" | "Decaying"

export type DeathGhostPoint = {
	PosX: number,
	PosY: number,
	PosZ: number,
	Cause: string,
	RaiderName: string,
}

export type DefenseLogEntry = {
	Id: string,
	RaiderUserId: number,
	RaiderName: string,
	TargetTier: number,
	Defended: boolean,
	LivesSpent: number,
	MaxLives: number,
	RewardScrap: number,
	Timestamp: number,
	GhostsShown: boolean,
	DeathPoints: { DeathGhostPoint },
	Summary: string,
}

export type BlueprintPieceEntry = {
	PieceType: BuildPieceType,
	Tier: BuildTier,
	RelX: number,
	RelY: number,
	RelZ: number,
	RelRotY: number,
	MountSurface: DefenseMountSurface?,
	IsTc: boolean?,
}

export type BaseBlueprintSlot = {
	Id: string,
	Name: string,
	SavedAt: number,
	EncodedBlocks: string?,
	PieceCount: number?,
	Cost: { [string]: number }?,
	Pieces: { BlueprintPieceEntry }?,
}

export type BaseBlueprintSummary = {
	Id: string,
	Name: string,
	PieceCount: number,
	SavedAt: number,
	IsBuiltin: boolean,
	HasData: boolean,
	Cost: { [string]: number },
}

export type ToolCupboardState = {
	Uid: string,
	ContainerId: string,
	BaseTier: BaseTier,
	Status: ToolCupboardStatus,
	HourlyUpkeep: { [string]: number },
	ProtectedHours: number,
	PathValid: boolean,
	PathMessage: string?,
	DefenseUsed: number?,
	DefenseMax: number?,
	Slots: Inventory,
	DefenseLogs: { DefenseLogEntry }?,
	Blueprints: { BaseBlueprintSummary }?,
}

export type BaseData = {
	Pieces: { SavedBuildPiece },
	BaseTier: BaseTier,
	LastUpkeepTimestamp: number,
	SerializedBlocks: string?,
	ContainerSidecar: { [string]: { [string]: Slot } }?,
}

export type BuildingBlockData = SavedBuildPiece

export type QuantizedBlock = {
	Uid: string,
	Module: ModuleType,
	Tier: BuildingTier,
	QX: number,
	QY: number,
	QZ: number,
	YawStep: number,
	ParentUid: string?,
	SocketId: string?,
	MountSurface: DefenseMountSurface?,
	Hp: number,
}

export type BaseSnapshot = {
	OwnerUserId: number,
	OwnerName: string?,
	BaseTier: BaseTier,
	Pieces: { BuildingBlockData },
	QuantizedBlocks: { QuantizedBlock }?,
	SavedAt: number,
	IsPreset: boolean?,
}

export type TCState = ToolCupboardState

export type BuildPieceConfig = {
	Name: string,
	Category: BuildPieceCategory,
	Shape: BuildPieceShape,
	Cost: { [string]: number },
	BaseHp: number,
	Upgradeable: boolean,
	StorageSlots: number?,
	RequiredBaseTier: number?,
	MaxPerBase: number?,
	AssaultDeployable: boolean?,
	DefenseCost: number?,
	IsDefense: boolean?,
	AllowedMount: DefenseAllowedMount?,
}

export type BuildTierConfig = {
	Rank: number,
	Name: string,
	HpMultiplier: number,
	ExplosionResistance: number,
	ToolDamageMultiplier: number,
	Material: Enum.Material,
	Color: Color3,
	UpgradeCost: { [string]: number }?,
}

return {}
