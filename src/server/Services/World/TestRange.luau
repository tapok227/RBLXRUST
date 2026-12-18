--!strict
-- Боевой полигон, построенный кодом (greybox). Только Studio или Config.DevTools.TestRange.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Ballistics = require(ReplicatedStorage.Shared.Ballistics)
local Config = require(ReplicatedStorage.Shared.Config)
local RangeLayout = require(ReplicatedStorage.Shared.RangeLayout)
local Weapons = require(ReplicatedStorage.Shared.configs.Weapons)
local WeaponFeel = require(ReplicatedStorage.Shared.configs.WeaponFeel)
local Items = require(ReplicatedStorage.Shared.configs.Items)
local Dummies = require(ServerScriptService.Server.Services.Combat.Dummies)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)

local RANGE_FOLDER = "TestRange"
local DUMMIES_FOLDER = "TestDummies"
local DUMMY_RESPAWN_SECONDS = 3
local AMMO_PER_TYPE = 120
local STEEL = Color3.fromRGB(120, 125, 135)
local GROUND = Color3.fromRGB(88, 96, 84)
local YELLOW = Color3.fromRGB(240, 200, 60)

export type LastHit = {
	Target: string,
	Zone: string,
	Damage: number,
	Distance: number,
	Time: string,
	FlightTime: number?,
	Drop: number?,
}

local TestRange = {}
local lastHit: LastHit? = nil
local spawnPadRef: Part? = nil

local function newPart(parent: Instance, name: string, size: Vector3, position: Vector3, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.Position = position
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function newLabel(parent: Instance, text: string, font: Enum.Font): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.4
	label.Font = font
	label.TextScaled = true
	label.Text = text
	label.Parent = parent
	return label
end

local function addBillboard(part: BasePart, text: string, offsetY: number, width: number)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(width, 26)
	gui.StudsOffset = Vector3.new(0, offsetY, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 400
	gui.Parent = part
	newLabel(gui, text, Enum.Font.GothamBold)
end

type DummySpec = { Name: string, Position: Vector3, Moving: boolean? }

-- Гуманоидный манекен: имена частей понимает Ballistics.ClassifyHitZone (Head / UpperTorso / конечности).
local function buildDummy(parent: Instance, spec: DummySpec): Model
	local model = Instance.new("Model")
	model.Name = spec.Name
	local p = spec.Position
	local skin = Color3.fromRGB(200, 170, 120)
	local cloth = Color3.fromRGB(70, 90, 120)
	newPart(model, "LeftUpperLeg", Vector3.new(1, 2, 1), p + Vector3.new(-0.5, 1, 0), cloth)
	newPart(model, "RightUpperLeg", Vector3.new(1, 2, 1), p + Vector3.new(0.5, 1, 0), cloth)
	local lower = newPart(model, "LowerTorso", Vector3.new(2, 1, 1), p + Vector3.new(0, 2.5, 0), cloth)
	newPart(model, "UpperTorso", Vector3.new(2, 1.6, 1), p + Vector3.new(0, 3.8, 0), cloth)
	newPart(model, "LeftUpperArm", Vector3.new(1, 2, 1), p + Vector3.new(-1.5, 3.8, 0), skin)
	newPart(model, "RightUpperArm", Vector3.new(1, 2, 1), p + Vector3.new(1.5, 3.8, 0), skin)
	local head = newPart(model, "Head", Vector3.new(1.2, 1.2, 1.2), p + Vector3.new(0, 5.3, 0), skin)
	model.PrimaryPart = lower

	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = 100
	humanoid.Health = 100
	humanoid.NameDisplayDistance = 0
	humanoid.HealthDisplayDistance = 0
	humanoid.Parent = model

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "HpBillboard"
	billboard.Size = UDim2.fromOffset(150, 24)
	billboard.StudsOffset = Vector3.new(0, 1.8, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 350
	billboard.Parent = head
	newLabel(billboard, spec.Name, Enum.Font.GothamBold).Name = "HpLabel"

	if spec.Moving == true then
		local basePivot = model:GetPivot()
		local alpha = Instance.new("NumberValue")
		alpha.Changed:Connect(function(v: number)
			model:PivotTo(basePivot + Vector3.new(RangeLayout.MovingOffset(v), 0, 0))
		end)
		local tween = TweenService:Create(
			alpha,
			TweenInfo.new(5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1, true),
			{ Value = 1 }
		)
		tween:Play()
		model.Destroying:Connect(function()
			tween:Cancel()
			alpha:Destroy()
		end)
	end

	-- Died не срабатывает у заякоренного гуманоида без HumanoidRootPart: следим за HP.
	local respawning = false
	humanoid.HealthChanged:Connect(function(hp: number)
		if respawning or hp > 0 then
			return
		end
		respawning = true
		task.delay(DUMMY_RESPAWN_SECONDS, function()
			if model.Parent ~= nil then
				model:Destroy()
				buildDummy(parent, spec)
			end
		end)
	end)

	model.Parent = parent
	return model
end

local function getOrCreateFolder(name: string): Folder
	local existing = Workspace:FindFirstChild(name)
	if existing ~= nil and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = Workspace
	return folder
end

local function buildLanes(root: Folder, origin: Vector3)
	for _, distance in RangeLayout.LaneDistances do
		local pos = RangeLayout.LanePosition(origin, distance, 0)
		local strip = Vector3.new(RangeLayout.Width - 20, 0.2, 0.6)
		newPart(root, string.format("Lane_%d", distance), strip, pos + Vector3.new(0, 0.1, 0), YELLOW)
		local post = newPart(
			root,
			string.format("LanePost_%d", distance),
			Vector3.new(1, 6, 1),
			pos + Vector3.new(-30, 3, 0),
			YELLOW
		)
		addBillboard(post, string.format("%d studs", distance), 4, 110)
		local gongPos = RangeLayout.LanePosition(origin, distance, RangeLayout.GongLateral)
		local stand = newPart(
			root,
			string.format("GongStand_%d", distance),
			Vector3.new(0.6, 3, 0.6),
			gongPos + Vector3.new(0, 1.5, 0),
			STEEL
		)
		stand.Material = Enum.Material.Metal
		local gong = newPart(
			root,
			string.format("Gong_%d", distance),
			Vector3.new(0.5, 4, 4),
			gongPos + Vector3.new(0, 5, 0),
			STEEL
		)
		gong.Shape = Enum.PartType.Cylinder
		gong.Material = Enum.Material.Metal
		gong.CFrame = CFrame.new(gong.Position) * CFrame.Angles(0, math.rad(90), 0)
		gong:SetAttribute("TestRangeGong", distance)
	end
end

local function buildTargets(root: Folder, origin: Vector3, dummies: Folder)
	for _, distance in RangeLayout.DummyDistances do
		buildDummy(dummies, {
			Name = string.format("Dummy_%d", distance),
			Position = RangeLayout.LanePosition(origin, distance, RangeLayout.DummyLateral),
		})
	end
	buildDummy(dummies, {
		Name = "Dummy_Moving_50",
		Position = RangeLayout.LanePosition(origin, RangeLayout.MovingDistance, 0),
		Moving = true,
	})
	local wallPos = RangeLayout.LanePosition(origin, RangeLayout.CoverDistance, RangeLayout.CoverLateral)
	newPart(root, "CoverWall", Vector3.new(14, 8, 1), wallPos + Vector3.new(0, 4, 0), Color3.fromRGB(110, 100, 90))
	buildDummy(dummies, {
		Name = "Dummy_Cover_108",
		Position = wallPos + Vector3.new(0, 0, RangeLayout.CoverDummyBehind),
	})
end

local function buildHitBoard(root: Folder, origin: Vector3, dummies: Folder)
	local board =
		newPart(root, "HitBoard", Vector3.new(18, 9, 0.5), origin + Vector3.new(-24, 8, 6), Color3.fromRGB(25, 25, 30))
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.Parent = board
	local label = newLabel(gui, "Последнее попадание:\n—", Enum.Font.Code)
	label.TextColor3 = Color3.fromRGB(120, 255, 140)

	Dummies.OnHit(
		function(model: Model, hitPart: BasePart, damage: number, distance: number, _: Player, info: Dummies.HitInfo?)
			if not model:IsDescendantOf(dummies) then
				return
			end
			local zone = Ballistics.ClassifyHitZone(hitPart)
			local clock = os.date("%H:%M:%S")
			local flightTime = if info ~= nil then info.FlightTime else nil
			local drop = if info ~= nil then info.Drop else nil
			lastHit = {
				Target = model.Name,
				Zone = zone,
				Damage = damage,
				Distance = distance,
				Time = clock,
				FlightTime = flightTime,
				Drop = drop,
			}
			label.Text = RangeLayout.FormatHit(model.Name, zone, damage, distance, clock, flightTime, drop)
		end
	)
end

local weaponIds: { string } = {}
local ammoIds: { string } = {}

local function collectRangedLoadout()
	local ammoSet: { [string]: boolean } = {}
	for id, cfg in Weapons do
		if cfg.Category == "Ranged" then
			table.insert(weaponIds, id)
			if cfg.AmmoId ~= nil then
				ammoSet[cfg.AmmoId] = true
			end
		end
	end
	-- Сначала оружие с видом от 1-го лица (configs/WeaponFeel): ровно 6 — весь хотбар; гранаты — в рюкзак.
	table.sort(weaponIds, function(x: string, y: string): boolean
		local fx, fy = WeaponFeel.Get(x) ~= nil, WeaponFeel.Get(y) ~= nil
		if fx ~= fy then
			return fx
		end
		return x < y
	end)
	for ammoId in ammoSet do
		table.insert(ammoIds, ammoId)
	end
	table.sort(ammoIds)
end

function TestRange.GiveLoadout(player: Player)
	if #weaponIds == 0 then
		collectRangedLoadout()
	end
	-- Только полигон (Studio/DevTools): данные Studio сохраняются между запусками и забивают слоты,
	-- а AddItem молча оставляет остаток — поэтому набор выдаётся в пустой инвентарь.
	InventoryService.ClearInventory(player)
	for _, id in weaponIds do
		InventoryService.AddItem(player, id, 1)
	end
	-- Не больше одной пачки на тип: гранаты (MaxStack 5) иначе забивают все 30 слотов и патроны не влезают.
	for _, ammoId in ammoIds do
		local item = Items[ammoId]
		local count = if item ~= nil then math.min(AMMO_PER_TYPE, item.MaxStack) else AMMO_PER_TYPE
		InventoryService.AddItem(player, ammoId, count)
	end
end

function TestRange.Teleport(player: Player, where: string): boolean
	local character = player.Character
	if character == nil then
		return false
	end
	if where == "range" and spawnPadRef ~= nil then
		local pos = spawnPadRef.Position + Vector3.new(0, 4, 0)
		character:PivotTo(CFrame.lookAt(pos, pos + Vector3.new(0, 0, 100)))
		return true
	elseif where == "spawn" then
		local spawnLoc = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
		local target = if spawnLoc ~= nil then spawnLoc.Position + Vector3.new(0, 5, 0) else Vector3.new(0, 10, 0)
		character:PivotTo(CFrame.new(target))
		return true
	end
	return false
end

function TestRange.GetLastHit(): LastHit?
	return lastHit
end

local function buildPads(root: Folder, origin: Vector3): Part
	local spawnPad = newPart(
		root,
		"RangeSpawnPad",
		Vector3.new(10, 0.4, 10),
		origin + Vector3.new(0, 0.2, -20),
		Color3.fromRGB(60, 140, 220)
	)
	addBillboard(spawnPad, "Test range", 4, 110)

	local rack = newPart(
		root,
		"LoadoutRack",
		Vector3.new(4, 5, 2),
		origin + Vector3.new(10, 2.5, -20),
		Color3.fromRGB(150, 110, 60)
	)
	addBillboard(rack, "Loadout (all ranged + ammo)", 4, 220)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Take loadout"
	prompt.ObjectText = "Test range"
	prompt.HoldDuration = 0.4
	prompt.MaxActivationDistance = 10
	prompt.Parent = rack
	prompt.Triggered:Connect(TestRange.GiveLoadout)

	local exitPad = newPart(
		root,
		"ReturnPad",
		Vector3.new(8, 0.4, 8),
		origin + Vector3.new(-10, 0.2, -20),
		Color3.fromRGB(70, 190, 90)
	)
	addBillboard(exitPad, "Back to spawn", 4, 130)
	local busy: { [Player]: boolean } = {}
	exitPad.Touched:Connect(function(other: BasePart)
		local character = other:FindFirstAncestorOfClass("Model")
		local player = if character ~= nil then Players:GetPlayerFromCharacter(character) else nil
		if player == nil or busy[player] then
			return
		end
		busy[player] = true
		TestRange.Teleport(player, "spawn")
		task.delay(2, function()
			busy[player] = nil
		end)
	end)
	return spawnPad
end

local function shouldTeleportOnJoin(): boolean
	return RunService:IsStudio()
		and Config.DevTools.SpawnAtTestRange == true
		and Workspace:GetAttribute("DevPlace") == nil
		and game.PlaceId ~= Config.Places.PlayerBase
end

function TestRange.Build(): Folder?
	if Workspace:FindFirstChild(RANGE_FOLDER) ~= nil then
		return nil
	end
	local origin = Config.DevTools.TestRangeOrigin
	local root = Instance.new("Folder")
	root.Name = RANGE_FOLDER
	local dummies = getOrCreateFolder(DUMMIES_FOLDER)

	newPart(
		root,
		"Ground",
		Vector3.new(RangeLayout.Width, 2, RangeLayout.Length),
		RangeLayout.GroundCenter(origin),
		GROUND
	)
	buildLanes(root, origin)
	buildTargets(root, origin, dummies)
	buildHitBoard(root, origin, dummies)
	spawnPadRef = buildPads(root, origin)
	root.Parent = Workspace

	if shouldTeleportOnJoin() then
		local function moveToRange(player: Player)
			if player.Character ~= nil then
				player.Character:WaitForChild("HumanoidRootPart", 5)
				TestRange.Teleport(player, "range")
			end
		end
		local function onPlayer(player: Player)
			player.CharacterAdded:Connect(function()
				moveToRange(player)
			end)
			task.spawn(moveToRange, player)
		end
		Players.PlayerAdded:Connect(onPlayer)
		for _, player in Players:GetPlayers() do
			onPlayer(player)
		end
	end
	return root
end

function TestRange.IsEnabled(): boolean
	return RunService:IsStudio() or Config.DevTools.TestRange == true
end

return TestRange
