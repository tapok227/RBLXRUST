-- Raid end-to-end smoke (verified 2026-12-17, phase 1). datamodel_type = "Server", during Play.
-- Expected: entered=true, pieces>0, damage hit=true, inRaidAfter=false, leftPieces=0, ok=true.
local Players = game:GetService("Players")
local t = os.clock()
while (#Players:GetPlayers() == 0 or Players:GetPlayers()[1].Character == nil) and os.clock() - t < 25 do
	task.wait(0.5)
end
local p = Players:GetPlayers()[1]
local S = game:GetService("ServerScriptService").Server.Services
local RaidService = require(S.RaidService)
local RaidState = require(S.Raid.RaidState)
local RaidStash = require(S.Raid.RaidStash)
local RaidLifecycle = require(S.Raid.RaidLifecycle)
local out = {}
local ok, err = pcall(function()
	table.insert(out, "entered=" .. tostring(RaidService.EnterStudioMockRaid(p, -1, 0)))
	task.wait(2)
	local s = RaidState.ActiveSessions[p]
	if not s then
		return
	end
	local n, uid = 0, nil
	for u, rec in s.Pieces do
		n += 1
		if rec.Piece.PieceType ~= "tool_cupboard" then
			uid = u
		end
	end
	table.insert(out, string.format("pieces=%d tc=%s", n, tostring(s.TcPieceUid)))
	local hit, destroyed = RaidService.DamageRaidPiece(uid, 50, "Explosion", p)
	table.insert(out, string.format("damage hit=%s destroyed=%s", tostring(hit), tostring(destroyed)))
	RaidStash.StartTcHack(s)
	table.insert(out, "hackActive=" .. tostring(s.TcHackActive))
	local info = RaidService.GetActiveSessionInfo(p)
	table.insert(out, "timeLeft=" .. tostring(info and info.TimeLeft))
	RaidLifecycle.FailRaidSession(p, "QA abandon", false)
	task.wait(1)
	table.insert(out, "inRaidAfter=" .. tostring(RaidService.IsPlayerInRaid(p)))
	table.insert(out, "leftPieces=" .. tostring(#workspace.RaidTargetStructures:GetChildren()))
end)
table.insert(out, "ok=" .. tostring(ok) .. (err and (" err=" .. tostring(err)) or ""))
return table.concat(out, " | ")
