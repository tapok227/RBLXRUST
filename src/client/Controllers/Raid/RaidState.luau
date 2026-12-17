--!strict
-- Общее состояние RaidController: список целей, HUD, тревога, ссылки на UI. Скаляры меняй только через поля RaidState.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)

type RaidTargetInfo = Types.RaidTargetInfo
type RaidHudState = Types.RaidHudState

export type RaidControllerApi = {
	CloseTargetList: () -> (),
}

local RaidState = {}

local TIER_LABELS: { [string]: string } = {
	wood = "Wood",
	stone = "Stone",
	metal = "Metal",
	armored = "Armored",
}
RaidState.TIER_LABELS = TIER_LABELS
RaidState.currentHudState = nil :: RaidHudState?
local cachedTargets: { RaidTargetInfo } = {}
RaidState.cachedTargets = cachedTargets
RaidState.selectedTierFilter = 1
RaidState.currentFreeRefreshAt = 0
RaidState.currentRefreshCostScrap = Config.Raid.IntelPaidRefreshScrap
RaidState.reportToastToken = 0
RaidState.selectFrame = nil :: Frame?
RaidState.selectStatusLabel = nil :: TextLabel?
RaidState.playerTierBadgeLabel = nil :: TextLabel?
RaidState.freeRefreshButton = nil :: TextButton?
RaidState.paidRefreshButton = nil :: TextButton?
RaidState.targetListContainer = nil :: ScrollingFrame?
local tierFilterButtons: { [number]: TextButton } = {}
RaidState.tierFilterButtons = tierFilterButtons
RaidState.hudFrame = nil :: Frame?
RaidState.hudStatusLabel = nil :: TextLabel?
RaidState.hudMetaLabel = nil :: TextLabel?
RaidState.extractButton = nil :: TextButton?
RaidState.abandonButton = nil :: TextButton?
RaidState.reportToastLabel = nil :: TextLabel?
RaidState.alarmFrame = nil :: Frame?
RaidState.alarmBodyLabel = nil :: TextLabel?
RaidState.alarmTimerLabel = nil :: TextLabel?
RaidState.prepOverlayFrame = nil :: Frame?
RaidState.prepTimerLabel = nil :: TextLabel?
RaidState.activeAlarmRaidId = nil :: string?
RaidState.activeAlarmExpiresAt = 0
RaidState.activePrepEndsAt = 0

return RaidState
