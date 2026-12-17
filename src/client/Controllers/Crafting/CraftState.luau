--!strict
-- Общее состояние CraftingController: фильтр, верстак, активный крафт, ссылки на UI.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

type RecipeConfig = Types.RecipeConfig
type CraftingState = Types.CraftingState
type IngredientRowUI = {
	Id: string,
	Required: number,
	Label: TextLabel,
}
type RecipeCardUI = {
	Recipe: RecipeConfig,
	Card: Frame,
	CardStroke: UIStroke,
	StationLabel: TextLabel,
	IngredientRows: { IngredientRowUI },
	CraftButton: TextButton,
}
type FilterDef = {
	Key: string,
	Label: string,
}

export type CraftingControllerApi = {
	SetOpen: (open: boolean) -> (),
}

local CraftState = {}

local FILTERS: { FilterDef } = table.freeze({
	table.freeze({ Key = "All", Label = "All" }),
	table.freeze({ Key = "Available", Label = "Avail" }),
	table.freeze({ Key = "T0", Label = "T0" }),
	table.freeze({ Key = "T1", Label = "T1" }),
	table.freeze({ Key = "T2", Label = "T2" }),
	table.freeze({ Key = "T3", Label = "T3" }),
})
CraftState.FILTERS = FILTERS
local TIER_COLORS: { [number]: Color3 } = table.freeze({
	[1] = Color3.fromRGB(235, 170, 65),
	[2] = Color3.fromRGB(90, 175, 240),
	[3] = Color3.fromRGB(250, 205, 75),
})
CraftState.TIER_COLORS = TIER_COLORS
local COLOR_AFFORDABLE = Color3.fromRGB(110, 220, 120)
CraftState.COLOR_AFFORDABLE = COLOR_AFFORDABLE
local COLOR_MISSING = Color3.fromRGB(235, 100, 100)
CraftState.COLOR_MISSING = COLOR_MISSING
local COLOR_BTN_READY = Color3.fromRGB(58, 130, 75)
CraftState.COLOR_BTN_READY = COLOR_BTN_READY
local COLOR_BTN_DISABLED = Color3.fromRGB(60, 60, 70)
CraftState.COLOR_BTN_DISABLED = COLOR_BTN_DISABLED
local COLOR_FILTER_ACTIVE = Color3.fromRGB(66, 128, 195)
CraftState.COLOR_FILTER_ACTIVE = COLOR_FILTER_ACTIVE
local COLOR_FILTER_IDLE = Color3.fromRGB(40, 42, 50)
CraftState.COLOR_FILTER_IDLE = COLOR_FILTER_IDLE
local COLOR_TIER_OK = Color3.fromRGB(130, 220, 145)
CraftState.COLOR_TIER_OK = COLOR_TIER_OK
local COLOR_TIER_LOCKED = Color3.fromRGB(240, 140, 90)
CraftState.COLOR_TIER_LOCKED = COLOR_TIER_LOCKED
local COLOR_STROKE_READY = Color3.fromRGB(90, 175, 105)
CraftState.COLOR_STROKE_READY = COLOR_STROKE_READY
local COLOR_STROKE_IDLE = Color3.fromRGB(70, 70, 82)
CraftState.COLOR_STROKE_IDLE = COLOR_STROKE_IDLE
local COLOR_STROKE_LOCKED = Color3.fromRGB(65, 50, 54)
CraftState.COLOR_STROKE_LOCKED = COLOR_STROKE_LOCKED
CraftState.mainFrame = nil :: Frame?
CraftState.activeCraftPanel = nil :: Frame?
CraftState.statusLabel = nil :: TextLabel?
CraftState.progressFill = nil :: Frame?
CraftState.headerTierBadge = nil :: TextLabel?
CraftState.hudBadgeFrame = nil :: Frame?
CraftState.hudBadgeLabel = nil :: TextLabel?
CraftState.hudBadgeAccent = nil :: Frame?
CraftState.hudBadgeStroke = nil :: UIStroke?
local filterButtons: { [string]: TextButton } = {}
CraftState.filterButtons = filterButtons
local recipeCards: { RecipeCardUI } = {}
CraftState.recipeCards = recipeCards
CraftState.activeCraft = nil :: CraftingState?
CraftState.currentWorkbenchTier = 0
CraftState.nearCampfire = false
CraftState.activeFilter = "All"

return CraftState
