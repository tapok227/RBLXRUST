--!strict
-- Подмодуль BuildingGeometry (публичный API — через Shared.BuildingGeometry).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Frozen = require(ReplicatedStorage.Shared.Frozen)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildingConfig = require(ReplicatedStorage.Shared.configs.BuildingConfig)
local Common = require(script.Parent.Common)

type BuildPieceType = Types.BuildPieceType
type BuildSocketDef = Types.BuildSocketDef

local TRIANGLE_INRADIUS = Common.TRIANGLE_INRADIUS
local GRID_SIZE = Common.GRID_SIZE
local WALL_HEIGHT = Common.WALL_HEIGHT
local WALL_BODY_HEIGHT = Common.WALL_BODY_HEIGHT
local HALF_WALL_BODY_HEIGHT = Common.HALF_WALL_BODY_HEIGHT
local FLOOR_THICKNESS = Common.FLOOR_THICKNESS
local FOUNDATION_THICKNESS = Common.FOUNDATION_THICKNESS

local Sockets = {}

local function makeSquareSockets(topY: number, centerY: number): { BuildSocketDef }
	local h = GRID_SIZE * 0.5
	return Frozen.of({
		table.freeze({ Id = "Edge_1", Kind = "Edge", LocalCFrame = CFrame.new(0, 0, -h) }),
		table.freeze({
			Id = "Edge_2",
			Kind = "Edge",
			LocalCFrame = CFrame.new(h, 0, 0) * CFrame.Angles(0, math.rad(-90), 0),
		}),
		table.freeze({
			Id = "Edge_3",
			Kind = "Edge",
			LocalCFrame = CFrame.new(0, 0, h) * CFrame.Angles(0, math.rad(180), 0),
		}),
		table.freeze({
			Id = "Edge_4",
			Kind = "Edge",
			LocalCFrame = CFrame.new(-h, 0, 0) * CFrame.Angles(0, math.rad(90), 0),
		}),
		table.freeze({ Id = "Top", Kind = "Top", LocalCFrame = CFrame.new(0, topY, 0) }),
		table.freeze({ Id = "Center", Kind = "Center", LocalCFrame = CFrame.new(0, centerY, 0) }),
	} :: { BuildSocketDef })
end

local function makeTriangleSockets(topY: number, centerY: number): { BuildSocketDef }
	local r = TRIANGLE_INRADIUS
	return Frozen.of({
		table.freeze({
			Id = "Edge_1",
			Kind = "Edge",
			LocalCFrame = CFrame.Angles(0, math.rad(0), 0) * CFrame.new(0, 0, -r),
		}),
		table.freeze({
			Id = "Edge_2",
			Kind = "Edge",
			LocalCFrame = CFrame.Angles(0, math.rad(120), 0) * CFrame.new(0, 0, -r),
		}),
		table.freeze({
			Id = "Edge_3",
			Kind = "Edge",
			LocalCFrame = CFrame.Angles(0, math.rad(240), 0) * CFrame.new(0, 0, -r),
		}),
		table.freeze({ Id = "Top", Kind = "Top", LocalCFrame = CFrame.new(0, topY, 0) }),
		table.freeze({ Id = "Center", Kind = "Center", LocalCFrame = CFrame.new(0, centerY, 0) }),
	} :: { BuildSocketDef })
end

local SQUARE_FOUNDATION_SOCKETS = makeSquareSockets(FOUNDATION_THICKNESS + WALL_BODY_HEIGHT, FOUNDATION_THICKNESS)
local SQUARE_FLOOR_SOCKETS = makeSquareSockets(WALL_HEIGHT, FLOOR_THICKNESS)
local TRIANGLE_FOUNDATION_SOCKETS = makeTriangleSockets(FOUNDATION_THICKNESS + WALL_BODY_HEIGHT, FOUNDATION_THICKNESS)
local TRIANGLE_FLOOR_SOCKETS = makeTriangleSockets(WALL_HEIGHT, FLOOR_THICKNESS)
local WALL_SOCKETS: { BuildSocketDef } = Frozen.of({
	table.freeze({ Id = "WallTop", Kind = "WallTop", LocalCFrame = CFrame.new(0, WALL_BODY_HEIGHT, 0) }),
} :: { BuildSocketDef })
local HALF_WALL_SOCKETS: { BuildSocketDef } = Frozen.of({
	table.freeze({ Id = "WallTop", Kind = "WallTop", LocalCFrame = CFrame.new(0, HALF_WALL_BODY_HEIGHT, 0) }),
} :: { BuildSocketDef })
local SLOPED_ROOF_SOCKETS: { BuildSocketDef } = Frozen.of({
	table.freeze({ Id = "Edge_1", Kind = "Edge", LocalCFrame = CFrame.new(0, 0, -GRID_SIZE * 0.5) }),
	table.freeze({
		Id = "Edge_2",
		Kind = "Edge",
		LocalCFrame = CFrame.new(GRID_SIZE * 0.5, 0, 0) * CFrame.Angles(0, math.rad(-90), 0),
	}),
	table.freeze({
		Id = "Edge_3",
		Kind = "Edge",
		LocalCFrame = CFrame.new(0, 0, GRID_SIZE * 0.5) * CFrame.Angles(0, math.rad(180), 0),
	}),
	table.freeze({
		Id = "Edge_4",
		Kind = "Edge",
		LocalCFrame = CFrame.new(-GRID_SIZE * 0.5, 0, 0) * CFrame.Angles(0, math.rad(90), 0),
	}),
} :: { BuildSocketDef })
local EMPTY_SOCKETS: { BuildSocketDef } = Frozen.of({} :: { BuildSocketDef })

function Sockets.GetPieceSockets(pieceType: BuildPieceType): { BuildSocketDef }
	local canonical = Common.CanonicalPieceType(pieceType)
	local cfg = BuildingConfig.Pieces[canonical]
	if cfg == nil then
		return EMPTY_SOCKETS
	end
	if canonical == "quarter_wall" then
		return EMPTY_SOCKETS
	elseif canonical == "half_wall" then
		return HALF_WALL_SOCKETS
	elseif canonical == "sloped_roof" then
		return SLOPED_ROOF_SOCKETS
	end
	if cfg.Category == "Foundation" then
		return if cfg.Shape == "Square" then SQUARE_FOUNDATION_SOCKETS else TRIANGLE_FOUNDATION_SOCKETS
	elseif cfg.Category == "Floor" then
		return if cfg.Shape == "Square" then SQUARE_FLOOR_SOCKETS else TRIANGLE_FLOOR_SOCKETS
	elseif cfg.Category == "Wall" then
		return WALL_SOCKETS
	end
	return EMPTY_SOCKETS
end

function Sockets.GetSocketById(pieceType: BuildPieceType, socketId: string): BuildSocketDef?
	for _, def in Sockets.GetPieceSockets(pieceType) do
		if def.Id == socketId then
			return def
		end
	end
	return nil
end

function Sockets.IsSocketCompatible(
	parentType: BuildPieceType,
	socket: BuildSocketDef,
	childType: BuildPieceType
): boolean
	local canonicalParent = Common.CanonicalPieceType(parentType)
	local canonicalChild = Common.CanonicalPieceType(childType)
	local parentCfg = BuildingConfig.Pieces[canonicalParent]
	local childCfg = BuildingConfig.Pieces[canonicalChild]
	if parentCfg == nil or childCfg == nil then
		return false
	end
	if canonicalParent == "quarter_wall" then
		return false
	end

	if socket.Kind == "Edge" then
		if parentCfg.Category == "Foundation" then
			return childCfg.Category == "Foundation" or childCfg.Category == "Wall"
		elseif parentCfg.Category == "Floor" then
			return childCfg.Category == "Floor" or childCfg.Category == "Wall"
		end
	elseif socket.Kind == "Top" then
		return (parentCfg.Shape == "Square" and (canonicalChild == "roof" or canonicalChild == "sloped_roof"))
			or (parentCfg.Shape == "Triangle" and canonicalChild == "triangle_floor")
	elseif socket.Kind == "WallTop" then
		return childCfg.Category == "Wall" or childCfg.Category == "Floor"
	elseif socket.Kind == "Center" then
		if canonicalChild == "square_stairs" then
			return parentCfg.Shape == "Square"
		elseif canonicalChild == "triangle_stairs" then
			return parentCfg.Shape == "Triangle"
		elseif childCfg.Category == "Deployable" then
			if childCfg.IsDefense == true then
				return false
			end
			return parentCfg.Category == "Foundation" or parentCfg.Category == "Floor"
		end
	end
	return false
end

function Sockets.GetSocketSlotKey(socket: BuildSocketDef, childType: BuildPieceType, rotStep: number?): string
	local childCfg = BuildingConfig.Pieces[childType]
	if socket.Kind == "Edge" then
		return if childCfg ~= nil and childCfg.Category == "Wall" then socket.Id .. ":Wall" else socket.Id .. ":Surface"
	elseif socket.Kind == "Top" then
		return "Top:Floor"
	elseif socket.Kind == "Center" then
		return "Center:Interior"
	elseif socket.Kind == "WallTop" then
		if childCfg ~= nil and childCfg.Category == "Wall" then
			return "WallTop:Wall"
		end
		local side = (if typeof(rotStep) == "number" then math.floor(rotStep) else 0) % 2
		return string.format("WallTop:Floor_%d", side)
	end
	return socket.Id
end

function Sockets.ComputeSnappedCFrame(
	parentType: BuildPieceType,
	parentWorldCF: CFrame,
	socket: BuildSocketDef,
	childType: BuildPieceType,
	rotStep: number?
): CFrame
	local parentCfg = BuildingConfig.Pieces[parentType]
	local childCfg = BuildingConfig.Pieces[childType]
	local canonicalChild = Common.CanonicalPieceType(childType)
	local step = if typeof(rotStep) == "number" then math.floor(rotStep) else 0
	local socketWorldCF = parentWorldCF * socket.LocalCFrame
	if parentCfg == nil or childCfg == nil then
		return socketWorldCF
	end

	if socket.Kind == "Edge" then
		local wallYOffset = if parentCfg.Category == "Foundation" then FOUNDATION_THICKNESS else FLOOR_THICKNESS
		if childCfg.Category == "Wall" then
			return socketWorldCF * CFrame.new(0, wallYOffset, 0) * CFrame.Angles(0, math.rad((step % 2) * 180), 0)
		elseif canonicalChild == "sloped_roof" then
			return socketWorldCF * CFrame.new(0, 0, -GRID_SIZE * 0.5) * CFrame.Angles(0, math.rad((step % 4) * 90), 0)
		elseif childCfg.Shape == "Square" then
			return socketWorldCF * CFrame.new(0, 0, -GRID_SIZE * 0.5)
		elseif childCfg.Shape == "Triangle" then
			return socketWorldCF * CFrame.new(0, 0, -TRIANGLE_INRADIUS) * CFrame.Angles(0, math.rad(180), 0)
		end
	elseif socket.Kind == "Top" then
		if canonicalChild == "sloped_roof" then
			return socketWorldCF * CFrame.Angles(0, math.rad((step % 4) * 90), 0)
		end
		return socketWorldCF
	elseif socket.Kind == "WallTop" then
		local sideFlip = (step % 2) * 180
		if childCfg.Category == "Wall" then
			return socketWorldCF * CFrame.new(0, FLOOR_THICKNESS, 0) * CFrame.Angles(0, math.rad(sideFlip), 0)
		elseif canonicalChild == "sloped_roof" then
			local pitchYaw = ((step // 2) % 4) * 90
			return socketWorldCF
				* CFrame.Angles(0, math.rad(sideFlip), 0)
				* CFrame.new(0, 0, -GRID_SIZE * 0.5)
				* CFrame.Angles(0, math.rad(pitchYaw), 0)
		elseif childCfg.Shape == "Square" then
			return socketWorldCF * CFrame.Angles(0, math.rad(sideFlip), 0) * CFrame.new(0, 0, -GRID_SIZE * 0.5)
		elseif childCfg.Shape == "Triangle" then
			return socketWorldCF
				* CFrame.Angles(0, math.rad(sideFlip), 0)
				* CFrame.new(0, 0, -TRIANGLE_INRADIUS)
				* CFrame.Angles(0, math.rad(180), 0)
		end
	elseif socket.Kind == "Center" then
		local deg = if canonicalChild == "triangle_stairs" then (step % 3) * 120 else (step % 4) * 90
		return socketWorldCF * CFrame.Angles(0, math.rad(deg), 0)
	end
	return socketWorldCF
end

function Sockets.InferRotStepFromCFrame(
	parentType: BuildPieceType,
	parentWorldCF: CFrame,
	socket: BuildSocketDef,
	childType: BuildPieceType,
	requestedCF: CFrame,
	explicitRotStep: number?
): number
	if typeof(explicitRotStep) == "number" then
		return math.floor(explicitRotStep)
	end
	local bestStep = 0
	local bestDist = math.huge
	local reqYaw = Common.ExtractYawDegrees(requestedCF)
	for step = 0, 11 do
		local cand = Sockets.ComputeSnappedCFrame(parentType, parentWorldCF, socket, childType, step)
		local posDist = (cand.Position - requestedCF.Position).Magnitude
		local candYaw = Common.ExtractYawDegrees(cand)
		local yawDiff = math.abs(((candYaw - reqYaw + 180) % 360) - 180)
		local score = posDist * 10 + yawDiff * 0.05
		if score < bestDist then
			bestDist = score
			bestStep = step
		end
	end
	return bestStep
end

function Sockets.DoesPieceOccupySocket(
	parentType: BuildPieceType,
	parentWorldCF: CFrame,
	socket: BuildSocketDef,
	pieceType: BuildPieceType,
	piecePos: Vector3,
	tolerance: number?,
	rotStep: number?
): boolean
	if not Sockets.IsSocketCompatible(parentType, socket, pieceType) then
		return false
	end
	local cfg = BuildingConfig.Pieces[pieceType]
	if cfg == nil then
		return false
	end

	local eps = tolerance or 0.5
	if socket.Kind == "WallTop" and cfg.Category == "Floor" then
		local startStep = if typeof(rotStep) == "number" then math.floor(rotStep) % 2 else 0
		local endStep = if typeof(rotStep) == "number" then startStep else 1
		for step = startStep, endStep do
			local expected = Sockets.ComputeSnappedCFrame(parentType, parentWorldCF, socket, pieceType, step)
			if (expected.Position - piecePos).Magnitude <= math.max(eps, 1.5) then
				return true
			end
		end
		return false
	end

	local expected = Sockets.ComputeSnappedCFrame(parentType, parentWorldCF, socket, pieceType, 0)
	local limit = if socket.Kind == "Top" or socket.Kind == "Center" then math.max(eps, 1.5) else eps
	return (expected.Position - piecePos).Magnitude <= limit
end

return Sockets
