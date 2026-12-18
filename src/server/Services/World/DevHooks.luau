--!strict
-- ServerStorage.DevHook (BindableFunction): команды агентам/разработчику над ЖИВЫМИ сервисами. Только Studio или DevTools.Enabled.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Services = ServerScriptService.Server.Services
local InventoryService = require(Services.InventoryService)
local SurvivalService = require(Services.SurvivalService)
local CreativeService = require(Services.CreativeService)
local TestRange = require(Services.World.TestRange)

type Result = { ok: boolean, result: any?, err: string? }

local DevHooks = {}

local function fail(msg: string): Result
	return { ok = false, err = msg }
end

local function isNum(v: any): boolean
	return typeof(v) == "number" and v == v and math.abs(v) ~= math.huge
end

local function findPlayer(userId: any): Player?
	if not isNum(userId) then
		return nil
	end
	return Players:GetPlayerByUserId(userId :: number)
end

local commands: { [string]: (player: Player, args: { any }) -> Result } = {
	give = function(player, args)
		local itemId, count = args[2], args[3]
		if typeof(itemId) ~= "string" or not isNum(count) then
			return fail("give(userId, itemId: string, count: number)")
		end
		return { ok = true, result = InventoryService.AddItem(player, itemId, count :: number) }
	end,
	loadout = function(player)
		TestRange.GiveLoadout(player)
		return { ok = true }
	end,
	bleed = function(player, args)
		local duration = if isNum(args[2]) then args[2] :: number else 10
		local dps = if isNum(args[3]) then args[3] :: number else 2
		SurvivalService.ApplyBleeding(player, duration, dps)
		return { ok = true }
	end,
	damage = function(player, args)
		local amount = args[2]
		local humanoid = if player.Character ~= nil then player.Character:FindFirstChildOfClass("Humanoid") else nil
		if not isNum(amount) or humanoid == nil then
			return fail("damage(userId, amount: number) needs a live character")
		end
		return { ok = true, result = CreativeService.ApplyPlayerDamage(humanoid, amount :: number) }
	end,
	teleport = function(player, args)
		local where = args[2]
		if typeof(where) ~= "string" then
			return fail('teleport(userId, "range"|"spawn")')
		end
		return { ok = TestRange.Teleport(player, where) }
	end,
}

local function dispatch(command: any, args: any): Result
	if typeof(command) ~= "string" then
		return fail("command must be a string")
	end
	if command == "lastHit" then
		return { ok = true, result = TestRange.GetLastHit() }
	end
	local handler = commands[command]
	if handler == nil or typeof(args) ~= "table" then
		return fail("unknown command or bad args")
	end
	local player = findPlayer((args :: { any })[1])
	if player == nil then
		return fail("player not found")
	end
	return handler(player, args :: { any })
end

function DevHooks.Init()
	if not (RunService:IsStudio() or Config.DevTools.Enabled == true) then
		return
	end
	if ServerStorage:FindFirstChild("DevHook") ~= nil then
		return
	end
	local hook = Instance.new("BindableFunction")
	hook.Name = "DevHook"
	hook.OnInvoke = function(command: any, args: any): Result
		local ok, res = pcall(dispatch, command, args)
		if ok then
			return res
		end
		return fail(tostring(res))
	end
	hook.Parent = ServerStorage
end

return DevHooks
