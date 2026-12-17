--!strict
-- Общее состояние CombatController: прицел, разброс, ссылки на HUD.

local CombatState = {}

local TRACER_DURATION = 0.12
CombatState.TRACER_DURATION = TRACER_DURATION
local HITMARKER_DURATION = 0.15
CombatState.HITMARKER_DURATION = HITMARKER_DURATION
CombatState.hitmarkerToken = 0
CombatState.crosshairContainer = nil :: Frame?
local crosshairLines: { [string]: Frame } = {}
CombatState.crosshairLines = crosshairLines
CombatState.hitmarkerContainer = nil :: Frame?
local hitmarkerBars: { Frame } = {}
CombatState.hitmarkerBars = hitmarkerBars
CombatState.bowDrawBarBg = nil :: Frame?
CombatState.bowDrawBarFill = nil :: Frame?

return CombatState
