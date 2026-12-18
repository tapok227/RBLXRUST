--!strict
-- Только Studio: проверка «ощущения» без мыши. Сервер (DevHook "feel") шлёт DevFeel(cmd, arg), клиент выполняет
-- и отвечает снимком FirstPerson.DevReport(). Команды: report, select(itemId), aim(bool), burst(n).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local HotbarController = require(script.Parent.Parent.HotbarController)
local InventoryController = require(script.Parent.Parent.InventoryController)
local FirstPerson = require(script.Parent.FirstPerson)

type WeaponConfig = Types.WeaponConfig

export type Deps = {
	Fire: () -> (), -- обычный путь выстрела (как нажатие ЛКМ)
	GetEquipped: () -> (string, WeaponConfig),
	IsCrosshairVisible: () -> boolean,
}

local MAX_BURST = 60

local FeelDevHook = {}

local function selectItem(itemId: string): boolean
	for i = 1, Types.HOTBAR_SIZE do
		local slot = InventoryController.GetSlot(i)
		if slot ~= nil and slot.Id == itemId then
			HotbarController.SelectSlot(i)
			return true
		end
	end
	return false
end

local function burst(deps: Deps, count: number)
	local _, weapon = deps.GetEquipped()
	for _ = 1, math.clamp(math.floor(count), 1, MAX_BURST) do
		deps.Fire()
		task.wait(weapon.Cooldown + 0.01)
	end
end

function FeelDevHook.Init(deps: Deps)
	if not RunService:IsStudio() then
		return
	end
	local event = Net.GetEvent(Net.Events.DevFeel)
	event.OnClientEvent:Connect(function(cmd: any, arg: any)
		local note: string? = nil
		if cmd == "select" and typeof(arg) == "string" then
			note = if selectItem(arg) then "selected" else "item not in hotbar"
		elseif cmd == "aim" then
			FirstPerson.SetDevAim(arg == true)
		elseif cmd == "burst" and typeof(arg) == "number" and arg == arg then
			task.spawn(burst, deps, arg)
		end
		-- select/aim применяются в следующих кадрах: снимок — после короткой паузы.
		task.wait(if cmd == "report" or cmd == "burst" then 0 else 0.5)
		local report = FirstPerson.DevReport()
		report.Command = tostring(cmd)
		report.Note = note
		report.Equipped = (deps.GetEquipped())
		report.Crosshair = deps.IsCrosshairVisible()
		event:FireServer(report)
	end)
end

return FeelDevHook
