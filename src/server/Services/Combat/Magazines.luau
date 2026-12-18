--!strict
-- Магазины огнестрела (COMBAT_PLAN, Фаза 2b). Патроны лежат в Slot.Mag самого слота с оружием: едут вместе со
-- слотом при перемещении и сохранении; когда слот исчезает (смерть, сдача, крафт) — InventoryService возвращает
-- их россыпью. Перезарядка идёт на Heartbeat и прерывается сменой слота/оружия, смертью, телепортом; патроны
-- списываются из инвентаря только в момент завершения (под RunLocked "AttackAmmo", как и выстрел) — дюпа нет.
-- Клиенту — WeaponStateSync с примерным уровнем (MagazineMath.FillLevel), точное число не отправляется.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Shared.configs.Weapons)
local Net = require(ReplicatedStorage.Shared.Net)
local MagazineMath = require(ReplicatedStorage.Shared.MagazineMath)
local Services = ServerScriptService.Server.Services
local CreativeService = require(Services.CreativeService)
local DataService = require(Services.DataService)
local InventoryService = require(Services.InventoryService)
local SecurityService = require(Services.SecurityService)

type WeaponConfig = Types.WeaponConfig
type Slot = Types.Slot
type FillLevel = MagazineMath.FillLevel

export type WeaponStateKind = "ReloadStart" | "ReloadEnd" | "ReloadCancel" | "Check" | "Empty"

type Reload = {
	WeaponId: string,
	Weapon: WeaponConfig,
	SlotIndex: number,
	Slot: Slot, -- тот же table, что в data.Inventory: замена слота (RestoreSnapshot, перенос) прерывает перезарядку
	EndsAt: number,
}

local reloads: { [Player]: Reload } = {}
local isInitialized = false

local Magazines = {}

local function notify(player: Player, weaponId: string, kind: WeaponStateKind, fill: FillLevel, duration: number?)
	if player.Parent ~= Players then
		return
	end
	Net.GetEvent(Net.Events.WeaponStateSync):FireClient(player, {
		WeaponId = weaponId,
		Kind = kind,
		Fill = fill,
		Duration = duration,
	})
end

local function readRounds(slot: Slot, weapon: WeaponConfig): number
	return MagazineMath.SanitizeRounds(slot.Mag, weapon)
end

local function writeRounds(slot: Slot, rounds: number)
	slot.Mag = if rounds > 0 then rounds else nil
end

local function equippedMagazineWeapon(player: Player): (number, Slot?, WeaponConfig?)
	local index = InventoryService.GetEquippedSlot(player)
	local slot = InventoryService.GetSlot(player, index)
	if slot == nil or slot.Count <= 0 then
		return index, nil, nil
	end
	local weapon = Weapons[slot.Id]
	if weapon == nil or not MagazineMath.IsMagazineWeapon(weapon) then
		return index, nil, nil
	end
	return index, slot, weapon
end

-- Экипированный слот с weaponId; anySlot (только DevHook shoot) — первый такой слот инвентаря.
local function findWeaponSlot(player: Player, weaponId: string, anySlot: boolean): Slot?
	local equipped = InventoryService.GetSlot(player, InventoryService.GetEquippedSlot(player))
	if equipped ~= nil and equipped.Id == weaponId and equipped.Count > 0 then
		return equipped
	end
	if anySlot then
		for i = 1, Types.INVENTORY_SIZE do
			local slot = InventoryService.GetSlot(player, i)
			if slot ~= nil and slot.Id == weaponId and slot.Count > 0 then
				return slot
			end
		end
	end
	return nil
end

local function availableAmmo(player: Player, weapon: WeaponConfig): number
	if CreativeService.IsCreative(player) then
		return math.huge
	end
	return InventoryService.GetItemCount(player, weapon.AmmoId :: string)
end

local function cancelReload(player: Player)
	local reload = reloads[player]
	if reload == nil then
		return
	end
	reloads[player] = nil
	notify(
		player,
		reload.WeaponId,
		"ReloadCancel",
		MagazineMath.FillLevel(reload.Weapon, readRounds(reload.Slot, reload.Weapon))
	)
end

function Magazines.IsReloading(player: Player): boolean
	return reloads[player] ~= nil
end

-- Под SecurityService.RunLocked("AttackAmmo"): true — патрон из магазина списан (в креативе не списывается).
function Magazines.ConsumeRound(player: Player, weaponId: string, weapon: WeaponConfig, anySlot: boolean): boolean
	if reloads[player] ~= nil then
		-- Стрелять во время перезарядки нельзя; у дробовика попытка выстрела прерывает дозарядку.
		if weapon.ReloadPerRound == true then
			cancelReload(player)
		end
		return false
	end
	local slot = findWeaponSlot(player, weaponId, anySlot)
	if slot == nil then
		return false
	end
	local rounds = readRounds(slot, weapon)
	if rounds <= 0 then
		writeRounds(slot, 0)
		notify(player, weaponId, "Empty", "Empty")
		return false
	end
	if not CreativeService.IsCreative(player) then
		writeRounds(slot, rounds - 1)
	end
	return true
end

function Magazines.StartReload(player: Player): (boolean, string?)
	if reloads[player] ~= nil then
		return false, "already reloading"
	end
	if
		DataService.GetData(player) == nil
		or DataService.IsTransferLocked(player)
		or DataService.IsTeleporting(player)
		or SecurityService.IsTransactionLocked(player)
	then
		return false, "locked"
	end
	if SecurityService.GetAliveCharacterRoot(player) == nil then
		return false, "no live character"
	end
	local index, slot, weapon = equippedMagazineWeapon(player)
	if slot == nil or weapon == nil then
		return false, "no magazine weapon equipped"
	end
	local rounds = readRounds(slot, weapon)
	local load, duration = MagazineMath.PlanReload(weapon, rounds, availableAmmo(player, weapon))
	local fill = MagazineMath.FillLevel(weapon, rounds)
	if load <= 0 then
		notify(player, slot.Id, "Check", fill)
		return false, "full or no ammo"
	end
	reloads[player] = {
		WeaponId = slot.Id,
		Weapon = weapon,
		SlotIndex = index,
		Slot = slot,
		EndsAt = os.clock() + duration,
	}
	notify(player, slot.Id, "ReloadStart", fill, duration)
	return true, nil
end

local function finishReload(player: Player, reload: Reload)
	local nextDuration: number? = nil
	local done = SecurityService.RunLocked(player, "AttackAmmo", function()
		local weapon = reload.Weapon
		local ammoId = weapon.AmmoId :: string
		local creative = CreativeService.IsCreative(player)
		local rounds = readRounds(reload.Slot, weapon)
		local available = availableAmmo(player, weapon)
		local load = MagazineMath.PlanReload(weapon, rounds, available)
		if load > 0 and (creative or InventoryService.RemoveItem(player, ammoId, load)) then
			rounds += load
			available -= load
			writeRounds(reload.Slot, rounds)
		end
		if weapon.ReloadPerRound == true then
			local nextLoad, duration = MagazineMath.PlanReload(weapon, rounds, available)
			if nextLoad > 0 then
				nextDuration = duration
			end
		end
	end)
	if not done then
		return -- инвентарь занят другой транзакцией: повтор в следующем кадре
	end
	local fill = MagazineMath.FillLevel(reload.Weapon, readRounds(reload.Slot, reload.Weapon))
	if nextDuration ~= nil then
		reload.EndsAt = os.clock() + nextDuration
		notify(player, reload.WeaponId, "ReloadStart", fill, nextDuration)
		return
	end
	reloads[player] = nil
	notify(player, reload.WeaponId, "ReloadEnd", fill)
end

local function stepReloads()
	local now = os.clock()
	for player, reload in reloads do
		local index = InventoryService.GetEquippedSlot(player)
		local valid = player.Parent == Players
			and index == reload.SlotIndex
			and InventoryService.GetSlot(player, index) == reload.Slot
			and SecurityService.GetAliveCharacterRoot(player) ~= nil
			and not DataService.IsTeleporting(player)
		if not valid then
			cancelReload(player)
		elseif now >= reload.EndsAt then
			finishReload(player, reload)
		end
	end
end

local function onReloadRequest(player: Player)
	if not SecurityService.CheckRateLimit(player, Net.Events.ReloadRequest) then
		return
	end
	Magazines.StartReload(player)
end

local function onCheckMagRequest(player: Player)
	if not SecurityService.CheckRateLimit(player, Net.Events.CheckMagRequest) then
		return
	end
	local _, slot, weapon = equippedMagazineWeapon(player)
	if slot ~= nil and weapon ~= nil then
		notify(player, slot.Id, "Check", MagazineMath.FillLevel(weapon, readRounds(slot, weapon)))
	end
end

-- Только DevHook mag(userId): точное число патронов экипированного (или первого) магазинного оружия.
function Magazines.DevDescribe(player: Player): { [string]: any }?
	local _, slot, weapon = equippedMagazineWeapon(player)
	if slot == nil then
		for i = 1, Types.INVENTORY_SIZE do
			local candidate = InventoryService.GetSlot(player, i)
			local cfg = if candidate ~= nil then Weapons[candidate.Id] else nil
			if candidate ~= nil and cfg ~= nil and MagazineMath.IsMagazineWeapon(cfg) then
				slot, weapon = candidate, cfg
				break
			end
		end
	end
	if slot == nil or weapon == nil then
		return nil
	end
	local rounds = readRounds(slot, weapon)
	return {
		WeaponId = slot.Id,
		Rounds = rounds,
		MagSize = weapon.MagSize,
		Fill = MagazineMath.FillLevel(weapon, rounds),
		Reloading = reloads[player] ~= nil,
		Equipped = slot == InventoryService.GetSlot(player, InventoryService.GetEquippedSlot(player)),
	}
end

function Magazines.Forget(player: Player)
	reloads[player] = nil
end

function Magazines.Init()
	if isInitialized then
		return
	end
	isInitialized = true
	Net.GetEvent(Net.Events.ReloadRequest).OnServerEvent:Connect(onReloadRequest)
	Net.GetEvent(Net.Events.CheckMagRequest).OnServerEvent:Connect(onCheckMagRequest)
	RunService.Heartbeat:Connect(stepReloads)
end

return Magazines
