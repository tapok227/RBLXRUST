--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local InventoryController = require(script.Parent.InventoryController)
local Types = require(ReplicatedStorage.Shared.Types)
local State = require(script.Parent.ToolCupboard.TcState)
local TcView = require(script.Parent.ToolCupboard.TcView)
local TcGui = require(script.Parent.ToolCupboard.TcGui)

type ToolCupboardState = Types.ToolCupboardState
type DefenseLogEntry = Types.DefenseLogEntry
type BaseBlueprintSummary = Types.BaseBlueprintSummary

local parseTcSlots = TcView.parseTcSlots
local refreshUi = TcView.refreshUi
local createGui = TcGui.createGui

local isInitialized = false

local ToolCupboardController = {}

local function onToolCupboardSync(payloadAny: any)
	if payloadAny == nil then
		State.currentState = nil
		State.isOpen = false
		refreshUi()
		return
	end
	if type(payloadAny) ~= "table" or type(payloadAny.Uid) ~= "string" then
		return
	end

	local hourlyUpkeep: { [string]: number } = {}
	if type(payloadAny.HourlyUpkeep) == "table" then
		for k, v in payloadAny.HourlyUpkeep do
			if type(k) == "string" and type(v) == "number" then
				hourlyUpkeep[k] = v
			end
		end
	end

	local parsedLogs: { DefenseLogEntry } = {}
	if type(payloadAny.DefenseLogs) == "table" then
		for _, rawLog in payloadAny.DefenseLogs do
			if type(rawLog) == "table" and type(rawLog.RaiderName) == "string" then
				table.insert(parsedLogs, {
					Id = if type(rawLog.Id) == "string" then rawLog.Id else "",
					RaiderUserId = if type(rawLog.RaiderUserId) == "number" then rawLog.RaiderUserId else 0,
					RaiderName = rawLog.RaiderName,
					TargetTier = if type(rawLog.TargetTier) == "number" then rawLog.TargetTier else 1,
					Defended = rawLog.Defended == true,
					LivesSpent = if type(rawLog.LivesSpent) == "number" then rawLog.LivesSpent else 0,
					MaxLives = if type(rawLog.MaxLives) == "number" then rawLog.MaxLives else Config.Raid.MaxLives,
					RewardScrap = if type(rawLog.RewardScrap) == "number" then rawLog.RewardScrap else 0,
					Timestamp = if type(rawLog.Timestamp) == "number" then rawLog.Timestamp else 0,
					GhostsShown = rawLog.GhostsShown == true,
					DeathPoints = {},
					Summary = if type(rawLog.Summary) == "string" then rawLog.Summary else "",
				})
			end
		end
	end

	local parsedBlueprints: { BaseBlueprintSummary } = {}
	if type(payloadAny.Blueprints) == "table" then
		for _, rawBp in payloadAny.Blueprints do
			if type(rawBp) == "table" and type(rawBp.Id) == "string" and type(rawBp.Name) == "string" then
				local costMap: { [string]: number } = {}
				if type(rawBp.Cost) == "table" then
					for rId, rAmt in rawBp.Cost do
						if type(rId) == "string" and type(rAmt) == "number" and rAmt > 0 then
							costMap[rId] = math.floor(rAmt)
						end
					end
				end
				table.insert(parsedBlueprints, {
					Id = rawBp.Id,
					Name = rawBp.Name,
					PieceCount = if type(rawBp.PieceCount) == "number" then math.floor(rawBp.PieceCount) else 0,
					SavedAt = if type(rawBp.SavedAt) == "number" then math.floor(rawBp.SavedAt) else 0,
					IsBuiltin = rawBp.IsBuiltin == true,
					HasData = rawBp.HasData == true,
					Cost = costMap,
				})
			end
		end
	end

	State.currentState = {
		Uid = payloadAny.Uid,
		ContainerId = if type(payloadAny.ContainerId) == "string" then payloadAny.ContainerId else payloadAny.Uid,
		BaseTier = if type(payloadAny.BaseTier) == "number" then payloadAny.BaseTier else 0,
		Status = if payloadAny.Status == "Protected" then "Protected" else "Decaying",
		HourlyUpkeep = hourlyUpkeep,
		ProtectedHours = if type(payloadAny.ProtectedHours) == "number" then payloadAny.ProtectedHours else 0,
		PathValid = payloadAny.PathValid == true,
		PathMessage = if type(payloadAny.PathMessage) == "string" then payloadAny.PathMessage else nil,
		DefenseUsed = if type(payloadAny.DefenseUsed) == "number" then payloadAny.DefenseUsed else 0,
		DefenseMax = if type(payloadAny.DefenseMax) == "number" then payloadAny.DefenseMax else 60,
		Slots = parseTcSlots(payloadAny.Slots),
		DefenseLogs = parsedLogs,
		Blueprints = parsedBlueprints,
	}
	State.isOpen = true
	refreshUi()
end

function ToolCupboardController.IsOpen(): boolean
	return State.isOpen
end

function ToolCupboardController.Close()
	if not State.isOpen then
		return
	end
	State.isOpen = false
	refreshUi()
	Net.GetEvent(Net.Events.ToolCupboardAction):FireServer("Close")
end

function ToolCupboardController.GetState(): ToolCupboardState?
	return State.currentState
end

function ToolCupboardController.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	createGui()
	Net.GetEvent(Net.Events.ToolCupboardSync).OnClientEvent:Connect(onToolCupboardSync)
	InventoryController.OnChanged(function()
		if State.isOpen then
			refreshUi()
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if gameProcessedEvent then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape and State.isOpen then
			ToolCupboardController.Close()
		end
	end)
end

TcGui.Bind(ToolCupboardController)

return ToolCupboardController
