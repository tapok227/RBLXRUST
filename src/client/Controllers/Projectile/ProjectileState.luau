--!strict
-- Общее состояние ProjectileController: активные визуалы снарядов, экипированный визуал.

type ActiveVisualProjectile = {
	SimId: string,
	ServerId: string?,
	Model: Model,
	CreatedAt: number,
	CleanedUp: boolean,
}

local ProjectileState = {}

local VFX_FOLDER_NAME = "ClientProjectileVfx"
ProjectileState.VFX_FOLDER_NAME = VFX_FOLDER_NAME
local EXPLOSION_SOUND_ID = "rbxasset://sounds/impact_explosion_03.mp3"
ProjectileState.EXPLOSION_SOUND_ID = EXPLOSION_SOUND_ID
local TRAIL_FADE_DELAY = 0.7
ProjectileState.TRAIL_FADE_DELAY = TRAIL_FADE_DELAY
local ARROW_STICK_DURATION = 3.0
ProjectileState.ARROW_STICK_DURATION = ARROW_STICK_DURATION
ProjectileState.vfxFolder = nil :: Folder?
ProjectileState.nextLocalSimSeq = 0
local activeVisualsBySimId: { [string]: ActiveVisualProjectile } = {}
ProjectileState.activeVisualsBySimId = activeVisualsBySimId
local activeVisualsByServerId: { [string]: ActiveVisualProjectile } = {}
ProjectileState.activeVisualsByServerId = activeVisualsByServerId
local pendingLocalQueue: { ActiveVisualProjectile } = {}
ProjectileState.pendingLocalQueue = pendingLocalQueue

return ProjectileState
