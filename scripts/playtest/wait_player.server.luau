-- Prefix for Play scenarios. datamodel_type = "Server".
-- Waits for the first player, its loaded profile and character; returns early on timeout.
-- NOTE: execute_luau has its OWN require cache: module-level state here is a copy,
-- not the live server state. Check Players/Workspace/attributes/Output instead.
local Players = game:GetService("Players")
local S = game:GetService("ServerScriptService").Server.Services
local DataService = require(S.DataService)
local t = os.clock()
while (#Players:GetPlayers() == 0 or Players:GetPlayers()[1].Character == nil) and os.clock() - t < 25 do
	task.wait(0.5)
end
local p = Players:GetPlayers()[1]
if not p then
	return "no player"
end
while DataService.GetData(p) == nil and os.clock() - t < 25 do
	task.wait(0.5)
end
-- <scenario goes below; collect results into `out` and end with: return table.concat(out, " | ")>
local out = { "player=" .. p.Name, "data=" .. tostring(DataService.GetData(p) ~= nil) }
