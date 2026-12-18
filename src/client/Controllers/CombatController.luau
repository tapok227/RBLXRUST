--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Shared.configs.Weapons)
local Projectiles = require(ReplicatedStorage.Shared.configs.Projectiles)
local Ammo = require(ReplicatedStorage.Shared.configs.Ammo)
local Consumables = require(ReplicatedStorage.Shared.configs.Consumables)
local Explosives = require(ReplicatedStorage.Shared.configs.Explosives)
local Net = require(ReplicatedStorage.Shared.Net)
local Ballistics = require(ReplicatedStorage.Shared.Ballistics)
local BulletMath = require(ReplicatedStorage.Shared.BulletMath)
local HotbarController = require(script.Parent.HotbarController)
local InventoryController = require(script.Parent.InventoryController)
local InventoryUIController = require(script.Parent.InventoryUIController)
local CraftingController = require(script.Parent.CraftingController)
local LootController = require(script.Parent.LootController)
local GatheringController = require(script.Parent.GatheringController)
local BuildingController = require(script.Parent.BuildingController)
local DefenseController = require(script.Parent.DefenseController)
local ToolCupboardController = require(script.Parent.ToolCupboardController)
local VendorController = require(script.Parent.VendorController)
local ProjectileController = require(script.Parent.ProjectileController)
local BlueprintController = require(script.Parent.BlueprintController)
local RecyclerController = require(script.Parent.RecyclerController)
local State = require(script.Parent.Combat.CombatState)
local CombatHud = require(script.Parent.Combat.CombatHud)
local WeaponState = require(script.Parent.Combat.WeaponState)
local MagazineMath = require(ReplicatedStorage.Shared.MagazineMath)

type WeaponConfig = Types.WeaponConfig

local createCrosshairGui = CombatHud.createCrosshairGui
local flashHitmarker = CombatHud.flashHitmarker
local spawnTracer = CombatHud.spawnTracer
local updateCrosshairSpreadOffset = CombatHud.updateCrosshairSpreadOffset

local AIM_RAY_MIN_DISTANCE = 250

local MAX_RECOIL_PITCH_RAD = math.rad(18)

local MAX_RECOIL_YAW_RAD = math.rad(12)

local lastLocalAttack = 0

local bowDrawing = false

local bowDrawStart = 0

local bowDrawSlot = 0

local bowDrawWeaponId = ""

local recoilPendingPitch = 0

local recoilPendingYaw = 0

local recoilRecoveryRate = 7.5

local recoilShotIndex = 0

local lastRecoilShotTime = 0

local isInitialized = false

local CombatController = {}

local function isAnyUiOpen(): boolean
	local localPlayer = Players.LocalPlayer
	local raidSelectOpen = localPlayer ~= nil and localPlayer:GetAttribute("RaidSelectOpen") == true
	return raidSelectOpen
		or InventoryUIController.IsOpen()
		or CraftingController.IsOpen()
		or LootController.IsOpen()
		or DefenseController.IsOpen()
		or ToolCupboardController.IsOpen()
		or VendorController.IsOpen()
		or BlueprintController.IsOpen()
		or RecyclerController.IsOpen()
end

local function hasAmmoInInventory(ammoId: string): boolean
	local localPlayer = Players.LocalPlayer
	if localPlayer ~= nil and localPlayer:GetAttribute("IsCreativeMode") == true then
		return true
	end
	for i = 1, Types.INVENTORY_SIZE do
		local slot = InventoryController.GetSlot(i)
		if slot ~= nil and slot.Id == ammoId and slot.Count > 0 then
			return true
		end
	end
	return false
end

local function getEquippedWeapon(): (string, WeaponConfig)
	local selectedSlot = HotbarController.GetSelectedSlot()
	local equipped = InventoryController.GetSlot(selectedSlot)
	if equipped ~= nil and equipped.Id ~= "FISTS" then
		local cfg = Weapons[equipped.Id]
		if cfg ~= nil then
			return equipped.Id, cfg
		end
	end
	return "fists", Weapons.FISTS
end

local function findTargetCharacterFromPart(inst: Instance): (Model?, boolean)
	local current: Instance? = inst
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") then
			local humanoid = current:FindFirstChildOfClass("Humanoid")
			if humanoid ~= nil then
				return current, inst.Name == "Head"
			end
		end
		current = current.Parent
	end
	return nil, false
end

local function isCombatBlockedByItem(): boolean
	local selectedSlot = HotbarController.GetSelectedSlot()
	local equippedItem = InventoryController.GetSlot(selectedSlot)
	return equippedItem ~= nil
		and (
			Consumables[equippedItem.Id] ~= nil
			or Explosives[equippedItem.Id] ~= nil
			or equippedItem.Id == "building_plan"
			or equippedItem.Id == "hammer"
			or equippedItem.Id == "repair_hammer"
		)
end

local function getAliveCharacter(): (Model?, BasePart?)
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return nil, nil
	end
	local character = localPlayer.Character
	if not character then
		return nil, nil
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not hrp or not hrp:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return nil, nil
	end
	return character, hrp
end

local function computeDynamicSpreadDeg(weapon: WeaponConfig, character: Model): number
	local base = weapon.BaseSpreadDeg or 0
	if base <= 0 and (weapon.MoveSpreadDeg or 0) <= 0 then
		return 0
	end

	local spread = base
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if humanoid ~= nil and hrp ~= nil and hrp:IsA("BasePart") then
		local state = humanoid:GetState()
		local airborne = humanoid.FloorMaterial == Enum.Material.Air
			or state == Enum.HumanoidStateType.Freefall
			or state == Enum.HumanoidStateType.Jumping
		local horizSpeed = Vector3.new(hrp.AssemblyLinearVelocity.X, 0, hrp.AssemblyLinearVelocity.Z).Magnitude
		if airborne then
			spread += weapon.AirSpreadDeg or 4.0
		elseif horizSpeed > 1.5 then
			spread += weapon.MoveSpreadDeg or 1.8
		elseif WeaponState.IsCrouching() then
			spread *= (weapon.CrouchSpreadMultiplier or 0.55)
		end
	end
	return math.max(0, spread)
end

local function applySpreadToDirection(unitDir: Vector3, spreadDeg: number): Vector3
	return BulletMath.SpreadDirection(unitDir, spreadDeg, nil)
end

-- Огнестрел: AmmoId есть в configs/Ammo и нет ProjectileId (иначе это стрела/ракета/граната).
local function getFirearmAmmo(weapon: WeaponConfig): Types.AmmoConfig?
	if weapon.ProjectileId ~= nil or weapon.AmmoId == nil then
		return nil
	end
	return Ammo[weapon.AmmoId]
end

local function applyRecoilKick(weapon: WeaponConfig)
	local pitchDeg = weapon.RecoilPitchDeg
	if pitchDeg == nil or pitchDeg <= 0 then
		return
	end

	local now = os.clock()
	if (now - lastRecoilShotTime) > 0.75 then
		recoilShotIndex = 0
	end
	recoilShotIndex += 1
	lastRecoilShotTime = now

	local yawDeg = 0
	local pattern = weapon.RecoilYawPattern
	if pattern ~= nil and #pattern > 0 then
		yawDeg = pattern[((recoilShotIndex - 1) % #pattern) + 1]
	end

	recoilRecoveryRate = weapon.RecoilRecoveryRate or 7.5
	recoilPendingPitch = math.clamp(recoilPendingPitch + math.rad(pitchDeg), 0, MAX_RECOIL_PITCH_RAD)
	recoilPendingYaw = math.clamp(recoilPendingYaw + math.rad(yawDeg), -MAX_RECOIL_YAW_RAD, MAX_RECOIL_YAW_RAD)
end

local function computeAimData(weapon: WeaponConfig): (Vector3?, Vector3?, Model?, boolean, Model?)
	local camera = Workspace.CurrentCamera
	local character, hrp = getAliveCharacter()
	if not camera or not character or not hrp then
		return nil, nil, nil, false, nil
	end

	local mouseLoc = UserInputService:GetMouseLocation()
	local unitRay = camera:ViewportPointToRay(mouseLoc.X, mouseLoc.Y)

	local excludeList: { Instance } = { character }
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	params.FilterDescendantsInstances = excludeList

	local rayDist = math.max(weapon.Range, AIM_RAY_MIN_DISTANCE)
	local result: RaycastResult? = nil
	for _ = 1, 6 do
		local hit = Workspace:Raycast(unitRay.Origin, unitRay.Direction * rayDist, params)
		if hit == nil then
			break
		end
		if
			Ballistics.IsIgnoredCharacterPart(hit.Instance)
			or (hit.Instance.CanCollide == false and findTargetCharacterFromPart(hit.Instance) == nil)
		then
			table.insert(excludeList, hit.Instance)
			params.FilterDescendantsInstances = excludeList
		else
			result = hit
			break
		end
	end

	local aimPoint = if result then result.Position else (unitRay.Origin + unitRay.Direction * rayDist)

	local targetModel: Model? = nil
	local isHeadshotHint = false
	if result then
		targetModel, isHeadshotHint = findTargetCharacterFromPart(result.Instance)
	end

	local head = character:FindFirstChild("Head")
	local origin = if head and head:IsA("BasePart") then head.Position else (hrp.Position + Vector3.new(0, 1.5, 0))

	local rawDir = aimPoint - origin
	local direction = if rawDir.Magnitude > 0.01 then rawDir.Unit else unitRay.Direction.Unit
	return origin, direction, targetModel, isHeadshotHint, character
end

local function cancelBowDraw()
	bowDrawing = false
	if State.bowDrawBarBg then
		State.bowDrawBarBg.Visible = false
	end
	if State.bowDrawBarFill then
		State.bowDrawBarFill.Size = UDim2.fromScale(0, 1)
	end
end

local function fireWeaponWithCharge(weaponId: string, weapon: WeaponConfig, chargeRatio: number)
	local origin, direction, targetModel, _isHeadshotHint, character = computeAimData(weapon)
	if origin == nil or direction == nil or character == nil then
		return
	end

	local spreadDeg = computeDynamicSpreadDeg(weapon, character)
	local finalDir = applySpreadToDirection(direction, spreadDeg)

	lastLocalAttack = os.clock()
	if weapon.ProjectileId ~= nil then
		local projCfg = Projectiles[weapon.ProjectileId]
		local speedOverride: number? = nil
		if projCfg ~= nil and projCfg.MinSpeed ~= nil and projCfg.MaxSpeed ~= nil then
			speedOverride = projCfg.MinSpeed + (projCfg.MaxSpeed - projCfg.MinSpeed) * math.clamp(chargeRatio, 0, 1)
		end
		ProjectileController.SpawnLocalProjectile(weapon.ProjectileId, origin, finalDir, character, speedOverride)
	else
		local ammo = getFirearmAmmo(weapon)
		if ammo ~= nil then
			-- Визуальное предсказание пуль; дробь сервер разбрасывает сам, здесь только похоже.
			local pellets = BulletMath.PelletCount(ammo)
			for _ = 1, pellets do
				local dir = if pellets > 1
					then applySpreadToDirection(finalDir, ammo.PelletSpreadDeg or 0)
					else finalDir
				ProjectileController.SpawnLocalProjectile(weapon.AmmoId :: string, origin, dir, character, nil)
			end
		end
	end

	local shotRequest: Types.BallisticShotRequest = {
		WeaponId = weaponId,
		Origin = origin,
		Direction = finalDir,
		ChargeRatio = chargeRatio,
		ClientTimestamp = Workspace:GetServerTimeNow(),
		TargetInstance = targetModel,
	}
	Net.GetEvent(Net.Events.AttackRequest):FireServer(shotRequest)
	applyRecoilKick(weapon)
end

local function handleAttackPress()
	if BuildingController.IsBuildMode() or isAnyUiOpen() or isCombatBlockedByItem() then
		return
	end

	local weaponId, weapon = getEquippedWeapon()
	if weapon.Category == "Melee" and GatheringController.IsCursorOnActiveNode() then
		return
	end

	local now = os.clock()
	if (now - lastLocalAttack) < weapon.Cooldown then
		return
	end

	-- Огнестрел: патроны в магазине (знает сервер), спринт и перезарядка — WeaponState; остальное — из инвентаря.
	if MagazineMath.IsMagazineWeapon(weapon) then
		if not WeaponState.CanFire(weapon) then
			return
		end
	elseif weapon.AmmoId ~= nil and not hasAmmoInInventory(weapon.AmmoId) then
		return
	end

	if getAliveCharacter() == nil then
		return
	end

	if weapon.DrawMinTime ~= nil and weapon.DrawFullTime ~= nil then
		bowDrawing = true
		bowDrawStart = now
		bowDrawSlot = HotbarController.GetSelectedSlot()
		bowDrawWeaponId = weaponId
		return
	end

	fireWeaponWithCharge(weaponId, weapon, 1.0)
end

local function handleAttackRelease()
	if not bowDrawing then
		return
	end

	local elapsed = os.clock() - bowDrawStart
	local startSlot = bowDrawSlot
	local startWeaponId = bowDrawWeaponId
	cancelBowDraw()

	if BuildingController.IsBuildMode() or isAnyUiOpen() or isCombatBlockedByItem() then
		return
	end
	if HotbarController.GetSelectedSlot() ~= startSlot then
		return
	end

	local weaponId, weapon = getEquippedWeapon()
	if weaponId ~= startWeaponId or weapon.DrawMinTime == nil or weapon.DrawFullTime == nil then
		return
	end
	if (os.clock() - lastLocalAttack) < weapon.Cooldown then
		return
	end
	if weapon.AmmoId ~= nil and not hasAmmoInInventory(weapon.AmmoId) then
		return
	end
	if elapsed < weapon.DrawMinTime then
		return
	end

	local span = math.max(0.01, weapon.DrawFullTime - weapon.DrawMinTime)
	local chargeRatio = math.clamp((elapsed - weapon.DrawMinTime) / span, 0, 1)
	fireWeaponWithCharge(weaponId, weapon, chargeRatio)
end

function CombatController.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	createCrosshairGui()
	WeaponState.Init()

	Net.GetEvent(Net.Events.AttackEffect).OnClientEvent:Connect(
		function(
			attacker: Player,
			weaponId: string,
			startPos: Vector3,
			endPos: Vector3,
			didHit: boolean,
			isHeadshot: boolean
		)
			if typeof(weaponId) ~= "string" or typeof(startPos) ~= "Vector3" or typeof(endPos) ~= "Vector3" then
				return
			end

			if attacker == Players.LocalPlayer and didHit == true then
				flashHitmarker(isHeadshot == true)
			end

			-- Пули игроков летят через ProjectileSpawn; трассер — только hitscan (выстрелы NPC: attacker == nil).
			local cfg = Weapons[weaponId]
			if
				cfg ~= nil
				and cfg.Category == "Ranged"
				and cfg.ProjectileId == nil
				and (attacker == nil or getFirearmAmmo(cfg) == nil)
			then
				spawnTracer(startPos, endPos, isHeadshot == true)
			end
		end
	)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if gameProcessedEvent then
			return
		end
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			handleAttackPress()
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			handleAttackRelease()
		end
	end)

	RunService:BindToRenderStep("CombatRecoil", Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		if math.abs(recoilPendingPitch) > 1e-4 or math.abs(recoilPendingYaw) > 1e-4 then
			local alpha = math.clamp(dt * recoilRecoveryRate, 0, 1)
			recoilPendingPitch *= (1 - alpha)
			recoilPendingYaw *= (1 - alpha)
			if math.abs(recoilPendingPitch) <= 1e-4 then
				recoilPendingPitch = 0
			end
			if math.abs(recoilPendingYaw) <= 1e-4 then
				recoilPendingYaw = 0
			end
			local camera = Workspace.CurrentCamera
			if camera ~= nil and (recoilPendingPitch ~= 0 or recoilPendingYaw ~= 0) then
				camera.CFrame = camera.CFrame * CFrame.Angles(recoilPendingPitch, recoilPendingYaw, 0)
			end
		end
	end)

	RunService.RenderStepped:Connect(function()
		local uiOpen = isAnyUiOpen()
		if State.crosshairContainer then
			State.crosshairContainer.Visible = not uiOpen
		end

		local weaponId, weapon = getEquippedWeapon()
		local char = getAliveCharacter()
		local curSpread = if char ~= nil then computeDynamicSpreadDeg(weapon, char) else 0
		updateCrosshairSpreadOffset(curSpread)

		if
			weapon.Automatic == true
			and not uiOpen
			and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
			and UserInputService:GetFocusedTextBox() == nil
		then
			handleAttackPress()
		end

		if bowDrawing then
			local invalidState = uiOpen
				or BuildingController.IsBuildMode()
				or isCombatBlockedByItem()
				or HotbarController.GetSelectedSlot() ~= bowDrawSlot
				or weaponId ~= bowDrawWeaponId
				or weapon.DrawMinTime == nil
				or weapon.DrawFullTime == nil
				or char == nil
				or (weapon.AmmoId ~= nil and not hasAmmoInInventory(weapon.AmmoId))
			if invalidState then
				cancelBowDraw()
				return
			end

			local elapsed = os.clock() - bowDrawStart
			local drawMin = weapon.DrawMinTime :: number
			local drawFull = weapon.DrawFullTime :: number
			local fillRatio = math.clamp(elapsed / math.max(0.01, drawFull), 0, 1)

			if State.bowDrawBarBg then
				State.bowDrawBarBg.Visible = true
			end
			if State.bowDrawBarFill then
				State.bowDrawBarFill.Size = UDim2.fromScale(fillRatio, 1)
				if elapsed < drawMin then
					State.bowDrawBarFill.BackgroundColor3 = Color3.fromRGB(150, 150, 160)
				elseif elapsed >= drawFull then
					State.bowDrawBarFill.BackgroundColor3 = Color3.fromRGB(85, 230, 120)
				else
					State.bowDrawBarFill.BackgroundColor3 = Color3.fromRGB(245, 200, 75)
				end
			end
		end
	end)
end

return CombatController
