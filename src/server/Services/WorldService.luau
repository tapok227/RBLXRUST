--!strict
-- Мир, собираемый кодом: полигон (Studio/DevTools), DevHook и достройка плейса PlayerBase.
local ServerScriptService = game:GetService("ServerScriptService")

local worldFolder = ServerScriptService.Server.Services.World
local BasePlaceBootstrap = require(worldFolder.BasePlaceBootstrap)
local DevHooks = require(worldFolder.DevHooks)
local TestRange = require(worldFolder.TestRange)

local WorldService = {}

function WorldService.Init()
	BasePlaceBootstrap.Run()
	if TestRange.IsEnabled() and not BasePlaceBootstrap.IsBasePlace() then
		TestRange.Build()
	end
	DevHooks.Init()
end

return WorldService
