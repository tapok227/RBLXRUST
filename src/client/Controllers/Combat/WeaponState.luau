--!strict
-- Огнестрел на клиенте (COMBAT_PLAN, Фаза 2b): R — перезарядка, T — проверка магазина, C — присед (переключение).
-- Магазин знает только сервер; сюда приходит WeaponStateSync с примерным уровнем. Клиент не шлёт выстрел во время
-- перезарядки, в спринте и SprintToFireDelay после него, и после «пусто» до перезарядки — сервер проверяет то же.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require(ReplicatedStorage.Shared.Net)
local MagazineMath = require(ReplicatedStorage.Shared.MagazineMath)
local HotbarController = require(script.Parent.Parent.HotbarController)
local InventoryController = require(script.Parent.Parent.InventoryController)
local Weapons = require(ReplicatedStorage.Shared.configs.Weapons)
local CombatHud = require(script.Parent.CombatHud)

type WeaponConfig = Types.WeaponConfig

local FILL_TEXT: { [string]: string } = {
	Full = "Магазин: полный",
	Almost = "Магазин: почти полный",
	Half = "Магазин: половина",
	Low = "Магазин: мало",
	Empty = "Магазин: пусто",
}
local STATUS_SECONDS = 1.6
local CAMERA_TWEEN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local reloading = false
local emptySlot: number? = nil -- слот хотбара, о котором сервер сказал «пусто»
local lastSprintAt = -math.huge
local isInitialized = false

local WeaponState = {}

local function localPlayerAttr(name: string): any
	local localPlayer = Players.LocalPlayer
	return if localPlayer ~= nil then localPlayer:GetAttribute(name) else nil
end

function WeaponState.IsCrouching(): boolean
	return localPlayerAttr("IsCrouching") == true
end

function WeaponState.IsReloading(): boolean
	return reloading
end

function WeaponState.CanFire(weapon: WeaponConfig): boolean
	if not MagazineMath.IsMagazineWeapon(weapon) then
		return true
	end
	if reloading or emptySlot == HotbarController.GetSelectedSlot() then
		return false
	end
	if localPlayerAttr("IsSprinting") == true then
		return false
	end
	return (os.clock() - lastSprintAt) >= (weapon.SprintToFireDelay or 0)
end

local function isHoldingMagazineWeapon(): boolean
	local slot = InventoryController.GetSlot(HotbarController.GetSelectedSlot())
	return slot ~= nil and MagazineMath.IsMagazineWeapon(Weapons[slot.Id])
end

local function onWeaponState(payload: any)
	if typeof(payload) ~= "table" or typeof(payload.Kind) ~= "string" then
		return
	end
	local fillText = FILL_TEXT[payload.Fill] or ""
	local kind = payload.Kind :: string
	if kind == "ReloadStart" then
		reloading = true
		emptySlot = nil
		CombatHud.showWeaponStatus("Перезарядка...", nil)
	elseif kind == "ReloadEnd" or kind == "ReloadCancel" then
		reloading = false
		CombatHud.showWeaponStatus(if kind == "ReloadEnd" then fillText else "", STATUS_SECONDS)
	elseif kind == "Check" then
		if payload.Fill ~= "Empty" and emptySlot == HotbarController.GetSelectedSlot() then
			emptySlot = nil
		end
		CombatHud.showWeaponStatus(fillText, STATUS_SECONDS)
	elseif kind == "Empty" then
		emptySlot = HotbarController.GetSelectedSlot()
		CombatHud.showWeaponStatus(fillText, STATUS_SECONDS)
	end
end

local function applyCrouchCamera()
	local character = if Players.LocalPlayer ~= nil then Players.LocalPlayer.Character else nil
	local humanoid = if character ~= nil then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid == nil then
		return
	end
	local offsetY = if WeaponState.IsCrouching() then Config.CROUCH_CAMERA_OFFSET_Y else 0
	TweenService:Create(humanoid, CAMERA_TWEEN, { CameraOffset = Vector3.new(0, offsetY, 0) }):Play()
end

function WeaponState.Init()
	if isInitialized then
		return
	end
	isInitialized = true
	local localPlayer = Players.LocalPlayer
	if localPlayer == nil then
		return
	end

	Net.GetEvent(Net.Events.WeaponStateSync).OnClientEvent:Connect(onWeaponState)

	localPlayer:GetAttributeChangedSignal("IsSprinting"):Connect(function()
		if localPlayer:GetAttribute("IsSprinting") ~= true then
			lastSprintAt = os.clock()
		end
	end)
	localPlayer:GetAttributeChangedSignal("IsCrouching"):Connect(applyCrouchCamera)
	localPlayer.CharacterAdded:Connect(function(character: Model)
		reloading = false
		character:WaitForChild("Humanoid", 10)
		applyCrouchCamera()
	end)
	HotbarController.SelectionChanged:Connect(function()
		-- Сервер сам прервёт перезарядку и пришлёт ReloadCancel; не блокируем выстрел до его ответа.
		reloading = false
		CombatHud.showWeaponStatus("", nil)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if gameProcessedEvent or UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		-- R занята и поворотом в режиме строительства: Remote шлём, только если в руках магазинное оружие.
		if input.KeyCode == Enum.KeyCode.R and isHoldingMagazineWeapon() then
			Net.GetEvent(Net.Events.ReloadRequest):FireServer()
		elseif input.KeyCode == Enum.KeyCode.T and isHoldingMagazineWeapon() then
			Net.GetEvent(Net.Events.CheckMagRequest):FireServer()
		elseif input.KeyCode == Enum.KeyCode.C then
			Net.GetEvent(Net.Events.CrouchStateRequest):FireServer(not WeaponState.IsCrouching())
		end
	end)
end

return WeaponState
