--!strict
-- Общее состояние BuildingController: константы, режимы, превью, ссылки на UI. Скаляры меняй только через поля BuildState.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

type BuildPieceType = Types.BuildPieceType
type SavedBuildPiece = Types.SavedBuildPiece
type DefenseMountSurface = Types.DefenseMountSurface
type PieceButtonUI = {
	PieceType: BuildPieceType,
	Button: TextButton,
	Stroke: UIStroke,
	CostLabel: TextLabel,
}

export type BuildingControllerApi = {
	IsBaseMode: () -> boolean,
	CanBuild: () -> boolean,
	IsBuildMode: () -> boolean,
	SetBuildMode: (enabled: boolean) -> (),
}

local BuildState = {}

local COLOR_GHOST_VALID_GRID = Color3.fromRGB(65, 220, 115)
BuildState.COLOR_GHOST_VALID_GRID = COLOR_GHOST_VALID_GRID
local COLOR_GHOST_VALID_SOCKET = Color3.fromRGB(65, 155, 255)
BuildState.COLOR_GHOST_VALID_SOCKET = COLOR_GHOST_VALID_SOCKET
local COLOR_GHOST_INVALID = Color3.fromRGB(235, 70, 70)
BuildState.COLOR_GHOST_INVALID = COLOR_GHOST_INVALID
local COLOR_BTN_DEFAULT = Color3.fromRGB(36, 36, 44)
BuildState.COLOR_BTN_DEFAULT = COLOR_BTN_DEFAULT
local COLOR_BTN_SELECTED = Color3.fromRGB(56, 86, 62)
BuildState.COLOR_BTN_SELECTED = COLOR_BTN_SELECTED
local COLOR_STROKE_DEFAULT = Color3.fromRGB(80, 80, 92)
BuildState.COLOR_STROKE_DEFAULT = COLOR_STROKE_DEFAULT
local COLOR_STROKE_SELECTED = Color3.fromRGB(115, 225, 130)
BuildState.COLOR_STROKE_SELECTED = COLOR_STROKE_SELECTED
local COLOR_ACTION_ACTIVE = Color3.fromRGB(185, 135, 45)
BuildState.COLOR_ACTION_ACTIVE = COLOR_ACTION_ACTIVE
local COLOR_DEMOLISH_ACTIVE = Color3.fromRGB(175, 55, 55)
BuildState.COLOR_DEMOLISH_ACTIVE = COLOR_DEMOLISH_ACTIVE
local COLOR_ACTION_IDLE = Color3.fromRGB(52, 52, 62)
BuildState.COLOR_ACTION_IDLE = COLOR_ACTION_IDLE
local PLACE_RAY_DISTANCE = 64
BuildState.PLACE_RAY_DISTANCE = PLACE_RAY_DISTANCE
local SOCKET_SEARCH_RADIUS_FOUNDATION = 8.0
BuildState.SOCKET_SEARCH_RADIUS_FOUNDATION = SOCKET_SEARCH_RADIUS_FOUNDATION
local SOCKET_SEARCH_RADIUS_OTHER = 10.5
BuildState.SOCKET_SEARCH_RADIUS_OTHER = SOCKET_SEARCH_RADIUS_OTHER
local SOCKET_OCCUPY_EPSILON = 0.55
BuildState.SOCKET_OCCUPY_EPSILON = SOCKET_OCCUPY_EPSILON
BuildState.savedPieces = {} :: { SavedBuildPiece }
BuildState.selectedPieceIndex = 1
BuildState.currentRotStep = 0
BuildState.currentYawDeg = 0
BuildState.manualBuildMode = false
BuildState.toolMode = "None" :: "None" | "Build" | "Hammer" | "RepairHammer" | "DefenseItem"
BuildState.upgradeModeToggle = false
BuildState.demolishModeToggle = false
BuildState.previewCFrame = nil :: CFrame?
BuildState.previewParentUid = nil :: string?
BuildState.previewSocketId = nil :: string?
BuildState.previewRotStep = 0
BuildState.previewMountSurface = nil :: DefenseMountSurface?
BuildState.previewPlaceable = false
BuildState.previewStatusMessage = ""
BuildState.hammerStatusMessage = ""
BuildState.hammerStatusValid = true
BuildState.selectedMapIndex = 1
BuildState.feedbackToken = 0
BuildState.baseActionBar = nil :: Frame?
BuildState.baseTierBadge = nil :: TextLabel?
BuildState.defenseCapacityBadge = nil :: TextLabel?
BuildState.mapCycleBtn = nil :: TextButton?
BuildState.buildToggleBtn = nil :: TextButton?
BuildState.deployToMapBtn = nil :: TextButton?
BuildState.feedbackToastLabel = nil :: TextLabel?
BuildState.buildMenuFrame = nil :: Frame?
BuildState.statusInfoLabel = nil :: TextLabel?
BuildState.rotButton = nil :: TextButton?
BuildState.upgradeToggleBtn = nil :: TextButton?
BuildState.demolishToggleBtn = nil :: TextButton?
local pieceButtons: { PieceButtonUI } = {}
BuildState.pieceButtons = pieceButtons
BuildState.ghostModel = nil :: Model?
BuildState.ghostPieceType = nil :: BuildPieceType?
BuildState.ghostMountSurface = nil :: DefenseMountSurface?
BuildState.targetHighlight = nil :: Highlight?
local cachedPreviewRayParams = RaycastParams.new()
cachedPreviewRayParams.FilterType = Enum.RaycastFilterType.Exclude
cachedPreviewRayParams.IgnoreWater = true
BuildState.cachedPreviewRayParams = cachedPreviewRayParams
BuildState.cachedPreviewExcludes = {} :: { Instance }
local cachedHammerRayParams = RaycastParams.new()
cachedHammerRayParams.FilterType = Enum.RaycastFilterType.Include
BuildState.cachedHammerRayParams = cachedHammerRayParams

return BuildState
