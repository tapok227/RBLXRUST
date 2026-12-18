--!strict
-- Достраивает недостающее в плейсе PlayerBase (земля, граница участка, спавн, свет). Идемпотентно, ничего не удаляет.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local PLOT_SIZE = 200
local GROUND_SIZE = 400
local BOUNDARY_NAME = "BasePlotBoundary"
local GROUND_NAME = "BaseGround"

local BasePlaceBootstrap = {}

function BasePlaceBootstrap.IsBasePlace(): boolean
	if game.PlaceId == Config.Places.PlayerBase then
		return true
	end
	return RunService:IsStudio() and Workspace:GetAttribute("DevPlace") == "PlayerBase"
end

local function getOrigin(): Vector3
	local attr = Workspace:GetAttribute("BaseOrigin") -- то же, что читает BaseService.GetBaseOrigin
	if typeof(attr) == "CFrame" then
		return (attr :: CFrame).Position
	end
	return Vector3.zero
end

local function makePart(name: string, size: Vector3, position: Vector3, color: Color3, collide: boolean): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.Position = position
	part.Color = color
	part.Material = Enum.Material.Grass
	part.CanCollide = collide
	part.CanQuery = collide
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

function BasePlaceBootstrap.Run()
	if not BasePlaceBootstrap.IsBasePlace() then
		return
	end
	local origin = getOrigin()

	-- Studio-эмуляция режима базы (BaseService.IsBaseMode читает ForceBaseMode).
	if RunService:IsStudio() and Workspace:GetAttribute("DevPlace") == "PlayerBase" then
		Workspace:SetAttribute("ForceBaseMode", true)
	end

	local groundHit = Workspace:Raycast(origin + Vector3.new(0, 20, 0), Vector3.new(0, -60, 0))
	if Workspace:FindFirstChild(GROUND_NAME) == nil and groundHit == nil then
		local size = Vector3.new(GROUND_SIZE, 2, GROUND_SIZE)
		makePart(GROUND_NAME, size, origin + Vector3.new(0, -1, 0), Color3.fromRGB(96, 124, 84), true).Parent =
			Workspace
	end

	if Workspace:FindFirstChild(BOUNDARY_NAME) == nil then
		local folder = Instance.new("Folder")
		folder.Name = BOUNDARY_NAME
		local half = PLOT_SIZE / 2
		local strips = {
			{ Vector3.new(PLOT_SIZE, 0.2, 1), Vector3.new(0, 0.1, -half) },
			{ Vector3.new(PLOT_SIZE, 0.2, 1), Vector3.new(0, 0.1, half) },
			{ Vector3.new(1, 0.2, PLOT_SIZE), Vector3.new(-half, 0.1, 0) },
			{ Vector3.new(1, 0.2, PLOT_SIZE), Vector3.new(half, 0.1, 0) },
		}
		for index, strip in strips do
			local part = makePart(
				string.format("Edge_%d", index),
				strip[1],
				origin + strip[2],
				Color3.fromRGB(240, 200, 60),
				false
			)
			part.Material = Enum.Material.Neon
			part.Parent = folder
		end
		folder.Parent = Workspace
	end

	if Workspace:FindFirstChildWhichIsA("SpawnLocation", true) == nil then
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "BaseSpawn"
		spawn.Anchored = true
		spawn.Neutral = true
		spawn.Size = Vector3.new(8, 1, 8)
		spawn.Position = origin + Vector3.new(0, 0.5, PLOT_SIZE / 2 + 10)
		spawn.Parent = Workspace
	end

	Lighting.ClockTime = 14
	Lighting.Brightness = 2
	Lighting.Ambient = Color3.fromRGB(110, 110, 120)
	Lighting.OutdoorAmbient = Color3.fromRGB(130, 130, 140)
end

return BasePlaceBootstrap
