--!strict
-- POI-ящики: регистрация из папки мира, промпт, опустошение и респавн.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local LootTables = require(ReplicatedStorage.Shared.configs.LootTables)
local LootState = require(ServerScriptService.Server.Services.Loot.LootState)

type ServerContainer = LootState.ServerContainer
type LootServiceApi = LootState.LootServiceApi

local DEPLETED_TRANSPARENCY = LootState.DEPLETED_TRANSPARENCY
local containers = LootState.Containers
local isValidPositiveNumber = LootState.IsValidPositiveNumber
local closeAllViewers = LootState.CloseAllViewers
local collectPartSnapshots = LootState.CollectPartSnapshots

local nextPoiFallbackId = 0

-- API LootService приходит через Bind (прямой require дал бы цикл).
local LootService: LootServiceApi = nil :: any

local LootPoi = {}

function LootPoi.Bind(service: LootServiceApi)
	LootService = service
end

local function depletePoiContainer(container: ServerContainer)
	container.Depleted = true
	container.Model:SetAttribute("Depleted", true)
	closeAllViewers(container)

	if container.Prompt then
		container.Prompt.Enabled = false
	end

	for _, snapshot in container.Parts do
		snapshot.Part.Transparency = DEPLETED_TRANSPARENCY
		snapshot.Part.CanCollide = false
		snapshot.Part.CanQuery = false
	end

	local effectiveRespawnTime = container.RespawnTime
	if RunService:IsStudio() then
		local override = container.Model:GetAttribute("RespawnTimeOverride")
		if isValidPositiveNumber(override) then
			effectiveRespawnTime = override :: number
		end
	end

	container.RespawnToken += 1
	local token = container.RespawnToken
	local tableId = container.TableId
	if not tableId then
		return
	end

	task.delay(effectiveRespawnTime, function()
		if containers[container.ContainerId] ~= container or container.RespawnToken ~= token then
			return
		end
		if not container.Model.Parent then
			return
		end

		container.Slots = LootService.RollLootTable(tableId)
		container.Depleted = false
		container.Model:SetAttribute("Depleted", false)

		for _, snapshot in container.Parts do
			snapshot.Part.Transparency = snapshot.OriginalTransparency
			snapshot.Part.CanCollide = snapshot.OriginalCanCollide
			snapshot.Part.CanQuery = snapshot.OriginalCanQuery
		end

		if container.Prompt then
			container.Prompt.Enabled = true
		end
	end)
end

local function bindPrompt(container: ServerContainer, prompt: ProximityPrompt)
	if container.PromptConn ~= nil then
		container.PromptConn:Disconnect()
	end
	container.PromptConn = prompt.Triggered:Connect(function(viewer: Player)
		LootService.OpenContainerForPlayer(viewer, container.ContainerId)
	end)
end

local function registerPoiCrate(model: Instance)
	if not model:IsA("Model") then
		return
	end

	local tableIdAttr = model:GetAttribute("LootTable")
	if typeof(tableIdAttr) ~= "string" or #tableIdAttr == 0 then
		return
	end

	local tableConfig = LootTables[tableIdAttr]
	if not tableConfig then
		warn(string.format('[LootService] Unknown LootTable "%s" on "%s"', tableIdAttr, model.Name))
		return
	end

	local primaryPart = model.PrimaryPart
	if not primaryPart then
		warn(string.format('[LootService] POI crate "%s" has no PrimaryPart', model.Name))
		return
	end

	local containerId: string
	local crateIdAttr = model:GetAttribute("CrateId")
	if typeof(crateIdAttr) == "string" and #crateIdAttr > 0 and containers[crateIdAttr] == nil then
		containerId = crateIdAttr
	else
		repeat
			nextPoiFallbackId += 1
			containerId = string.format("poi_crate_%d", nextPoiFallbackId)
		until containers[containerId] == nil
		model:SetAttribute("CrateId", containerId)
	end

	local titleAttr = model:GetAttribute("ContainerTitle")
	local title: string
	if typeof(titleAttr) == "string" and #titleAttr > 0 then
		title = titleAttr
	elseif tableIdAttr == "elite_crate" then
		title = "Elite Crate"
	elseif tableIdAttr == "military_crate" then
		title = "Military Crate"
	elseif tableIdAttr == "wooden_crate" then
		title = "Wooden Crate"
	else
		title = model.Name
	end

	local prompt = primaryPart:FindFirstChildOfClass("ProximityPrompt")
	if not prompt then
		local found = model:FindFirstChildWhichIsA("ProximityPrompt", true)
		if found and found:IsA("ProximityPrompt") then
			prompt = found
		end
	end
	if not prompt then
		local created = Instance.new("ProximityPrompt")
		created.Name = "SearchPrompt"
		created.ActionText = "Search Crate"
		created.ObjectText = title
		created.HoldDuration = 0
		created.MaxActivationDistance = 12
		created.RequiresLineOfSight = false
		created.Parent = primaryPart
		prompt = created
	end

	local container: ServerContainer = {
		ContainerId = containerId,
		Kind = "POI",
		Title = title,
		OwnerName = title,
		TableId = tableIdAttr,
		RespawnTime = tableConfig.RespawnTime,
		ExpiresAt = 0,
		Depleted = false,
		Locked = false,
		MaxSlots = Types.INVENTORY_SIZE,
		AllowDeposit = false,
		OwnerUserId = nil,
		OnChanged = nil,
		Model = model,
		PrimaryPart = primaryPart,
		Prompt = prompt,
		Parts = collectPartSnapshots(model),
		Slots = LootService.RollLootTable(tableIdAttr),
		Viewers = {},
		RespawnToken = 0,
		PromptConn = nil,
		ExpireThread = nil,
	}

	containers[containerId] = container
	model:SetAttribute("ContainerId", containerId)
	model:SetAttribute("Depleted", false)

	if prompt then
		bindPrompt(container, prompt)
	end
end

local function scanPoiFolder()
	local poiFolder = Workspace:FindFirstChild("POI")
	if not poiFolder then
		warn("[LootService] Workspace.POI folder not found")
		return
	end

	for _, descendant in poiFolder:GetDescendants() do
		if descendant:IsA("Model") and descendant:GetAttribute("LootTable") ~= nil then
			registerPoiCrate(descendant)
		end
	end
end

LootPoi.DepletePoiContainer = depletePoiContainer
LootPoi.BindPrompt = bindPrompt
LootPoi.ScanPoiFolder = scanPoiFolder

return LootPoi
