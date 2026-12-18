--!strict
-- ServerStorage.DevHook (BindableFunction): команды агентам/разработчику над ЖИВЫМИ сервисами. Только Studio или DevTools.Enabled.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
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
local CombatService = require(Services.CombatService)
local Magazines = require(Services.Combat.Magazines)
local Stamina = require(Services.Survival.Stamina)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(ReplicatedStorage.Shared.Net)

type Result = { ok: boolean, result: any?, err: string? }

local DevHooks = {}

local FEEL_REPORT_TIMEOUT = 2
-- Последний ответ клиента боя на DevFeel (Combat/FeelDevHook): снимок камеры/ADS/viewmodel.
local feelReports: { [Player]: { [string]: any } } = {}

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
		-- AddItem возвращает ОСТАТОК (не влезло), а не добавленное.
		local remaining = InventoryService.AddItem(player, itemId, count :: number)
		return { ok = remaining == 0, result = { Added = (count :: number) - remaining, Remaining = remaining } }
	end,
	count = function(player, args)
		local itemId = args[2]
		if typeof(itemId) ~= "string" then
			return fail("count(userId, itemId: string)")
		end
		return { ok = true, result = InventoryService.GetItemCount(player, itemId) }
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
	-- shoot(userId, weaponId, dummyName, partName = "UpperTorso", aimOffsetY = 0): прямая наводка из головы
	-- (без поправки на падение) через путь AttackRequest; результат — lastHit после полёта пули.
	shoot = function(player, args)
		local weaponId, dummyName = args[2], args[3]
		local partName = if typeof(args[4]) == "string" then args[4] :: string else "UpperTorso"
		local aimOffsetY = if isNum(args[5]) then args[5] :: number else 0
		local head = if player.Character ~= nil then player.Character:FindFirstChild("Head") else nil
		local dummies = Workspace:FindFirstChild("TestDummies")
		local dummy = if dummies ~= nil and typeof(dummyName) == "string"
			then dummies:FindFirstChild(dummyName)
			else nil
		local target = if dummy ~= nil then dummy:FindFirstChild(partName) else nil
		if typeof(weaponId) ~= "string" or head == nil or not head:IsA("BasePart") then
			return fail("shoot(userId, weaponId, dummyName, partName?, aimOffsetY?) needs a live character")
		end
		if target == nil or not target:IsA("BasePart") then
			return fail("dummy part not found")
		end
		local aimPoint = target.Position + Vector3.new(0, aimOffsetY, 0)
		CombatService.DevFire(player, weaponId, head.Position, (aimPoint - head.Position).Unit)
		return { ok = true, result = { Distance = (aimPoint - head.Position).Magnitude } }
	end,
	-- equip(userId, itemId): выбрать слот хотбара с этим предметом (на сервере).
	equip = function(player, args)
		local itemId = args[2]
		if typeof(itemId) ~= "string" then
			return fail("equip(userId, itemId: string)")
		end
		for i = 1, Types.HOTBAR_SIZE do
			local slot = InventoryService.GetSlot(player, i)
			if slot ~= nil and slot.Id == itemId then
				return { ok = InventoryService.DevSetEquippedSlot(player, i), result = i }
			end
		end
		return fail("item not in hotbar")
	end,
	-- reload(userId): перезарядка экипированного оружия, как по Remote ReloadRequest.
	reload = function(player)
		local ok, reason = Magazines.StartReload(player)
		return { ok = ok, err = reason }
	end,
	-- mag(userId): ТОЧНОЕ число патронов (только для тестов; игроку уходит лишь примерный уровень).
	mag = function(player)
		local info = Magazines.DevDescribe(player)
		return { ok = info ~= nil, result = info }
	end,
	sprint = function(player, args)
		if typeof(args[2]) ~= "boolean" then
			return fail("sprint(userId, on: boolean)")
		end
		Stamina.DevSetSprint(player, args[2] :: boolean)
		return { ok = true }
	end,
	crouch = function(player, args)
		if typeof(args[2]) ~= "boolean" then
			return fail("crouch(userId, on: boolean)")
		end
		Stamina.SetCrouching(player, args[2] :: boolean)
		local humanoid = if player.Character ~= nil then player.Character:FindFirstChildOfClass("Humanoid") else nil
		return {
			ok = Stamina.IsCrouching(player) == args[2],
			result = if humanoid ~= nil then humanoid.WalkSpeed else nil,
		}
	end,
	-- container(userId, containerId): слоты мешка/ящика (атрибут ContainerId у модели в Workspace.LootContainers).
	container = function(_player, args)
		local containerId = args[2]
		if typeof(containerId) ~= "string" then
			return fail("container(userId, containerId: string)")
		end
		local state = SurvivalService.GetContainerState(containerId)
		return { ok = state ~= nil, result = if state ~= nil then state.Slots else nil }
	end,
	-- feel(userId, cmd, arg): клиент боя — "report", "select" (itemId: выбрать слот хотбара), "aim" (bool),
	-- "burst" (n выстрелов через обычный путь клиента). Ответ — снимок клиента + WalkSpeed сервера.
	feel = function(player, args)
		local cmd = args[2]
		if typeof(cmd) ~= "string" then
			return fail('feel(userId, "report"|"select"|"aim"|"burst", arg?)')
		end
		feelReports[player] = nil
		Net.GetEvent(Net.Events.DevFeel):FireClient(player, cmd, args[3])
		local deadline = os.clock() + FEEL_REPORT_TIMEOUT
		while feelReports[player] == nil and os.clock() < deadline do
			task.wait(0.05)
		end
		local report = feelReports[player]
		if report == nil then
			return fail("no client report (client not running FeelDevHook?)")
		end
		local humanoid = if player.Character ~= nil then player.Character:FindFirstChildOfClass("Humanoid") else nil
		report.ServerWalkSpeed = if humanoid ~= nil then humanoid.WalkSpeed else nil
		report.ServerAiming = Stamina.IsAiming(player)
		return { ok = true, result = report }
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
	local devEnabled = RunService:IsStudio() or Config.DevTools.Enabled == true
	-- Слушатель есть всегда (иначе вызовы копятся в очереди Remote); вне Studio/DevTools ответы игнорируются.
	Net.GetEvent(Net.Events.DevFeel).OnServerEvent:Connect(function(player: Player, report: any)
		if devEnabled and typeof(report) == "table" then
			feelReports[player] = report
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		feelReports[player] = nil
	end)
	if not devEnabled then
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
