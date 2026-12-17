--!strict
-- Типы домена (реэкспортируются из Types/init.luau; импортируй через Shared.Types).

local BaseTypes = require(script.Parent.Base)
local InventoryTypes = require(script.Parent.Inventory)
type BaseTier = BaseTypes.BaseTier
type BuildTier = BaseTypes.BuildTier
type DeathGhostPoint = BaseTypes.DeathGhostPoint
type ItemBatchEntry = InventoryTypes.ItemBatchEntry

export type RaidTargetInfo = {
	UserId: number,
	DisplayName: string,
	PieceCount: number,
	BaseTier: number?,
	DangerLabel: string?,
	RewardLabel: string?,
	LaunchCost: { [string]: number }?,
	IsPreset: boolean?,
	DominantTier: BuildTier?,
	UsedDefenseCapacity: number?,
	MaxDefenseCapacity: number?,
	TurretCount: number?,
	TrapCount: number?,
	LootCategory: string?,
}

export type RaidIntelCard = RaidTargetInfo

export type RaidSessionState = {
	SessionId: string,
	AttackerUserId: number,
	TargetUserId: number,
	TargetName: string,
	TargetBaseTier: BaseTier,
	StartedAt: number,
	EndsAt: number,
	TcCaptured: boolean,
	TcHackProgress: number,
	TcHackActive: boolean,
	LivesLeft: number,
	MaxLives: number,
	Extracting: boolean,
	ExtractionEndsAt: number?,
	IsSelfRaid: boolean?,
}

export type TransferReason = "Extraction" | "ReturnToMap" | "StartRaid" | "RaidReturn" | "RaidDefense"

export type TransferPayload = {
	TransferId: string,
	UserId: number,
	Reason: TransferReason,
	SourcePlaceId: number,
	TargetPlaceId: number,
	IssuedAt: number,
	InventoryHash: string?,
	TargetBaseUserId: number?,
	MapKey: string?,
	LootItems: { ItemBatchEntry }?,
	RaidMetadata: { [string]: any }?,
	Consumed: boolean?,
	ConsumedAt: number?,
	ConsumedByJobId: string?,
}

export type TransferReceipt = {
	TransferId: string,
	UserId: number,
	Success: boolean,
	ProfileReleased: boolean,
	ProcessedAt: number,
	ErrorMessage: string?,
}

export type RaidIntelPool = {
	Tier: number,
	Targets: { RaidTargetInfo },
	FreeRefreshAt: number,
	RefreshCostScrap: number,
}

export type RaidHudState = {
	Active: boolean,
	TargetName: string,
	TargetBaseTier: number?,
	TimeLeft: number,
	StatusText: string?,
	TcCaptured: boolean?,
	TcHackProgress: number?,
	TcHackActive: boolean?,
	LivesLeft: number?,
	MaxLives: number?,
	StashItemCount: number?,
	CanExtract: boolean?,
	ExtractionActive: boolean?,
	ExtractionTimeLeft: number?,
	ExtractionTotalTime: number?,
}

export type RaidDefenseReport = {
	RaiderUserId: number?,
	RaiderName: string,
	TargetTier: number,
	Defended: boolean,
	LivesSpent: number?,
	MaxLives: number?,
	RewardScrap: number?,
	DeathPoints: { DeathGhostPoint }?,
	Timestamp: number,
	BonusItems: { [string]: number }?,
	Summary: string,
}

return {}
