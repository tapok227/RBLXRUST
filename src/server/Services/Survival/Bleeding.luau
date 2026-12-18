--!strict
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local Common = require(ServerScriptService.Server.Services.Survival.Common)

export type BleedState = {
	ExpiresAt: number,
	Dps: number,
}

local setAttributeIfChanged = Common.SetAttributeIfChanged
local getAliveCharacterParts = Common.GetAliveCharacterParts

local activeBleeds: { [Player]: BleedState } = {}

local Bleeding = {}

function Bleeding.ApplyBleeding(player: Player, duration: number, dps: number)
	if not SecurityService.IsFiniteNumber(duration) or duration <= 0 then
		return
	end
	if not SecurityService.IsFiniteNumber(dps) or dps <= 0 then
		return
	end
	if player.Parent ~= Players then
		return
	end
	if getAliveCharacterParts(player) == nil then
		return
	end

	local expiresAt = os.clock() + duration
	local existing = activeBleeds[player]
	if existing ~= nil then
		existing.ExpiresAt = math.max(existing.ExpiresAt, expiresAt)
		existing.Dps = math.max(existing.Dps, dps)
	else
		activeBleeds[player] = {
			ExpiresAt = expiresAt,
			Dps = dps,
		}
	end
	setAttributeIfChanged(player, "Bleeding", true)
end

function Bleeding.ClearBleeding(player: Player)
	activeBleeds[player] = nil
	if player.Parent == Players then
		setAttributeIfChanged(player, "Bleeding", false)
	end
end

function Bleeding.Get(player: Player): BleedState?
	return activeBleeds[player]
end

function Bleeding.Forget(player: Player)
	activeBleeds[player] = nil
end

return Bleeding
