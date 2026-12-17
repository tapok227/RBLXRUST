--!strict
-- Общее состояние ToolCupboardController: текущий шкаф, ссылки на UI.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

type ToolCupboardState = Types.ToolCupboardState
type TcSlotUI = {
	Index: number,
	Button: TextButton,
	NameLabel: TextLabel,
	CountLabel: TextLabel,
}
type DepositButtonUI = {
	ResourceId: string,
	Button: TextButton,
}

export type ToolCupboardControllerApi = {
	Close: () -> (),
}

local TcState = {}

local COLOR_BG = Color3.fromRGB(20, 22, 28)
TcState.COLOR_BG = COLOR_BG
local COLOR_SLOT = Color3.fromRGB(34, 38, 46)
TcState.COLOR_SLOT = COLOR_SLOT
local COLOR_STROKE = Color3.fromRGB(78, 84, 98)
TcState.COLOR_STROKE = COLOR_STROKE
local COLOR_OK = Color3.fromRGB(95, 225, 130)
TcState.COLOR_OK = COLOR_OK
local COLOR_WARN = Color3.fromRGB(240, 185, 80)
TcState.COLOR_WARN = COLOR_WARN
local COLOR_BAD = Color3.fromRGB(235, 85, 85)
TcState.COLOR_BAD = COLOR_BAD
TcState.mainFrame = nil :: Frame?
TcState.tierBadgeLabel = nil :: TextLabel?
TcState.statusBadgeLabel = nil :: TextLabel?
TcState.pathBadgeLabel = nil :: TextLabel?
TcState.upkeepLabel = nil :: TextLabel?
TcState.defenseCapLabel = nil :: TextLabel?
TcState.tabUpkeepBtn = nil :: TextButton?
TcState.tabBlueprintsBtn = nil :: TextButton?
TcState.upkeepTabFrame = nil :: Frame?
TcState.blueprintsTabFrame = nil :: Frame?
TcState.blueprintsListFrame = nil :: ScrollingFrame?
TcState.defenseLogListFrame = nil :: ScrollingFrame?
local slotUIs: { TcSlotUI } = {}
TcState.slotUIs = slotUIs
local depositButtons: { DepositButtonUI } = {}
TcState.depositButtons = depositButtons
TcState.currentState = nil :: ToolCupboardState?
TcState.activeTab = "Upkeep" :: "Upkeep" | "Blueprints"
TcState.isOpen = false

return TcState
