--!strict
-- Обработчики серверных событий рейда: список целей, HUD, отчёт, тревога.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage.Shared.Config)
local Types = require(ReplicatedStorage.Shared.Types)
local State = require(script.Parent.RaidState)
local RaidTargets = require(script.Parent.RaidTargets)

type RaidHudState = Types.RaidHudState

local cachedTargets = State.cachedTargets
local formatCostMap = RaidTargets.formatCostMap
local formatTimeMMSS = RaidTargets.formatTimeMMSS
local refreshTargetListUi = RaidTargets.refreshTargetListUi

local RaidEvents = {}

local function onRaidListSync(payloadAny: any)
	table.clear(cachedTargets)

	if type(payloadAny) ~= "table" then
		refreshTargetListUi()
		return
	end

	local rawTargets = payloadAny
	if type(payloadAny.Targets) == "table" then
		rawTargets = payloadAny.Targets
		if typeof(payloadAny.Tier) == "number" then
			State.selectedTierFilter = math.clamp(math.floor(payloadAny.Tier), 1, 3)
		end
		if typeof(payloadAny.FreeRefreshAt) == "number" then
			State.currentFreeRefreshAt = math.floor(payloadAny.FreeRefreshAt)
		end
		if typeof(payloadAny.RefreshCostScrap) == "number" then
			State.currentRefreshCostScrap = math.floor(payloadAny.RefreshCostScrap)
		end
	end

	for _, entry in rawTargets do
		if
			type(entry) == "table"
			and typeof(entry.UserId) == "number"
			and typeof(entry.DisplayName) == "string"
			and typeof(entry.PieceCount) == "number"
		then
			local parsedCost: { [string]: number }? = nil
			if type(entry.LaunchCost) == "table" then
				parsedCost = {}
				for k, v in entry.LaunchCost do
					if typeof(k) == "string" and typeof(v) == "number" and v > 0 then
						(parsedCost :: { [string]: number })[k] = v
					end
				end
			end
			table.insert(cachedTargets, {
				UserId = entry.UserId,
				DisplayName = entry.DisplayName,
				PieceCount = entry.PieceCount,
				BaseTier = if typeof(entry.BaseTier) == "number" then entry.BaseTier else 1,
				DangerLabel = if typeof(entry.DangerLabel) == "string" then entry.DangerLabel else nil,
				RewardLabel = if typeof(entry.RewardLabel) == "string" then entry.RewardLabel else nil,
				LaunchCost = parsedCost,
				IsPreset = entry.IsPreset == true,
				DominantTier = if typeof(entry.DominantTier) == "string"
					then entry.DominantTier :: Types.BuildTier
					else nil,
				UsedDefenseCapacity = if typeof(entry.UsedDefenseCapacity) == "number"
					then entry.UsedDefenseCapacity
					else nil,
				MaxDefenseCapacity = if typeof(entry.MaxDefenseCapacity) == "number"
					then entry.MaxDefenseCapacity
					else nil,
				TurretCount = if typeof(entry.TurretCount) == "number" then entry.TurretCount else nil,
				TrapCount = if typeof(entry.TrapCount) == "number" then entry.TrapCount else nil,
				LootCategory = if typeof(entry.LootCategory) == "string" then entry.LootCategory else nil,
			})
		end
	end

	refreshTargetListUi()
end

local function onRaidHudSync(stateAny: any)
	if type(stateAny) ~= "table" or typeof(stateAny.Active) ~= "boolean" then
		return
	end

	local targetName = if typeof(stateAny.TargetName) == "string" then stateAny.TargetName else "Target"
	local targetTier = if typeof(stateAny.TargetBaseTier) == "number" then stateAny.TargetBaseTier else nil
	local timeLeft = if typeof(stateAny.TimeLeft) == "number" then stateAny.TimeLeft else 0
	local statusText = if typeof(stateAny.StatusText) == "string" and #stateAny.StatusText > 0
		then stateAny.StatusText
		else nil
	local tcCaptured = stateAny.TcCaptured == true
	local tcHackActive = stateAny.TcHackActive == true
	local tcHackProgress = if typeof(stateAny.TcHackProgress) == "number" then stateAny.TcHackProgress else 0
	local livesLeft = if typeof(stateAny.LivesLeft) == "number" then stateAny.LivesLeft else Config.Raid.MaxLives
	local maxLives = if typeof(stateAny.MaxLives) == "number" then stateAny.MaxLives else Config.Raid.MaxLives
	local stashCount = if typeof(stateAny.StashItemCount) == "number" then stateAny.StashItemCount else 0
	local canExtract = stateAny.CanExtract == true
	local extractionActive = stateAny.ExtractionActive == true
	local extractionTimeLeft = if typeof(stateAny.ExtractionTimeLeft) == "number"
		then stateAny.ExtractionTimeLeft
		else 0
	local extractionTotalTime = if typeof(stateAny.ExtractionTotalTime) == "number"
		then stateAny.ExtractionTotalTime
		else Config.Raid.StashExtractionDuration

	if not stateAny.Active then
		State.currentHudState = nil
		if State.hudFrame then
			State.hudFrame.Visible = false
		end
		return
	end

	local state: RaidHudState = {
		Active = true,
		TargetName = targetName,
		TargetBaseTier = targetTier,
		TimeLeft = timeLeft,
		StatusText = statusText,
		TcCaptured = tcCaptured,
		TcHackProgress = tcHackProgress,
		TcHackActive = tcHackActive,
		LivesLeft = livesLeft,
		MaxLives = maxLives,
		StashItemCount = stashCount,
		CanExtract = canExtract,
		ExtractionActive = extractionActive,
		ExtractionTimeLeft = extractionTimeLeft,
		ExtractionTotalTime = extractionTotalTime,
	}
	State.currentHudState = state

	if State.hudFrame and State.hudStatusLabel then
		local tierTag = if targetTier ~= nil then string.format(" [T%d]", targetTier) else ""
		if extractionActive then
			State.hudStatusLabel.Text =
				string.format("STASH EXTRACTION (%ds) | %s%s", extractionTimeLeft, targetName, tierTag)
		elseif statusText ~= nil then
			State.hudStatusLabel.Text = string.format("RAIDING %s%s | %s", targetName, tierTag, statusText)
		else
			State.hudStatusLabel.Text =
				string.format("RAIDING %s%s | Time: %s", targetName, tierTag, formatTimeMMSS(timeLeft))
		end

		if State.hudMetaLabel then
			local tcText = if extractionActive
				then string.format(
					"Сирена активна! Выжить %ds/%ds",
					extractionTimeLeft,
					extractionTotalTime
				)
				elseif tcCaptured then "TC Captured — Extract Available"
				elseif tcHackActive then string.format("Hacking TC: %d%%", math.floor(tcHackProgress * 100 + 0.5))
				else "TC: Active (Hack or Destroy)"
			State.hudMetaLabel.Text =
				string.format("Lives: %d/%d  |  Stash: %d  |  %s", livesLeft, maxLives, stashCount, tcText)
			State.hudMetaLabel.TextColor3 = if extractionActive
				then Color3.fromRGB(255, 225, 110)
				elseif tcCaptured then Color3.fromRGB(130, 245, 165)
				elseif tcHackActive then Color3.fromRGB(255, 220, 115)
				else Color3.fromRGB(255, 210, 195)
		end

		if State.extractButton then
			if extractionActive then
				State.extractButton.BackgroundColor3 = Color3.fromRGB(205, 65, 55)
				State.extractButton.Text = string.format("Extracting %ds", extractionTimeLeft)
			else
				State.extractButton.BackgroundColor3 = if canExtract
					then Color3.fromRGB(36, 155, 82)
					else Color3.fromRGB(70, 74, 82)
				State.extractButton.Text = if canExtract then "Extract (18s)" else "TC Required"
			end
		end
		if State.abandonButton then
			State.abandonButton.Visible = true
		end
		State.hudFrame.Visible = true
	end
end

local function onRaidReportNotify(reportAny: any)
	if type(reportAny) ~= "table" or not State.reportToastLabel then
		return
	end
	local raiderName = if typeof(reportAny.RaiderName) == "string" then reportAny.RaiderName else "Raider"
	local targetTier = if typeof(reportAny.TargetTier) == "number" then reportAny.TargetTier else 1
	local defended = reportAny.Defended == true
	local bonusText = if type(reportAny.BonusItems) == "table"
		then formatCostMap(reportAny.BonusItems :: { [string]: number })
		else ""
	local msg = if defended
		then string.format(
			"Base Defended (T%d) vs %s! Bonus: %s",
			targetTier,
			raiderName,
			if #bonusText > 0 then bonusText else "None"
		)
		else string.format("Raid Alert (T%d): %s captured TC snapshot", targetTier, raiderName)

	State.reportToastToken += 1
	local myToken = State.reportToastToken
	local toastLabel = State.reportToastLabel :: TextLabel
	toastLabel.Text = msg
	toastLabel.BackgroundColor3 = if defended then Color3.fromRGB(36, 125, 76) else Color3.fromRGB(165, 90, 38)
	toastLabel.Visible = true
	task.delay(7.0, function()
		if State.reportToastToken == myToken and State.reportToastLabel then
			State.reportToastLabel.Visible = false
		end
	end)
end

local function onRaidAlarmNotify(payloadAny: any)
	if type(payloadAny) ~= "table" then
		return
	end
	local phase = if typeof(payloadAny.Phase) == "string" then payloadAny.Phase else "Prompt"
	local raidId = if typeof(payloadAny.RaidId) == "string" then payloadAny.RaidId else ""

	if phase == "Prompt" then
		local raiderName = if typeof(payloadAny.RaiderName) == "string" then payloadAny.RaiderName else "Raider"
		local tier = if typeof(payloadAny.TargetBaseTier) == "number" then payloadAny.TargetBaseTier else 1
		local acceptDur = if typeof(payloadAny.AcceptDuration) == "number"
			then payloadAny.AcceptDuration
			else Config.Raid.ActiveDefensePromptDuration
		State.activeAlarmRaidId = raidId
		State.activeAlarmExpiresAt = os.clock() + acceptDur
		if State.alarmBodyLabel then
			State.alarmBodyLabel.Text = string.format(
				"Вашу базу (Tier %d) штурмует %s! Вернуться к обороне?",
				tier,
				raiderName
			)
		end
		if State.alarmTimerLabel then
			State.alarmTimerLabel.Text = string.format("Осталось времени: %dс", math.ceil(acceptDur))
		end
		if State.alarmFrame then
			State.alarmFrame.Visible = true
		end
		if State.prepOverlayFrame then
			State.prepOverlayFrame.Visible = false
		end
		local alarmSound = Instance.new("Sound")
		alarmSound.SoundId = "rbxasset://sounds/action_falling.ogg"
		alarmSound.Volume = 0.7
		alarmSound.PlaybackSpeed = 1.6
		alarmSound.Parent = SoundService
		alarmSound:Play()
		alarmSound.Ended:Once(function()
			alarmSound:Destroy()
		end)
		task.delay(2.5, function()
			if alarmSound.Parent then
				alarmSound:Destroy()
			end
		end)
	elseif phase == "Prep" then
		local prepDur = if typeof(payloadAny.PrepDuration) == "number"
			then payloadAny.PrepDuration
			else Config.Raid.ActiveDefensePrepDuration
		State.activeAlarmRaidId = nil
		State.activeAlarmExpiresAt = 0
		State.activePrepEndsAt = os.clock() + prepDur
		if State.alarmFrame then
			State.alarmFrame.Visible = false
		end
		if State.prepTimerLabel then
			State.prepTimerLabel.Text =
				string.format("Телепортация к TC через %dс...", math.ceil(prepDur))
		end
		if State.prepOverlayFrame then
			State.prepOverlayFrame.Visible = true
		end
	elseif phase == "Active" or phase == "Ended" then
		State.activeAlarmRaidId = nil
		State.activeAlarmExpiresAt = 0
		State.activePrepEndsAt = 0
		if State.alarmFrame then
			State.alarmFrame.Visible = false
		end
		if State.prepOverlayFrame then
			State.prepOverlayFrame.Visible = false
		end
	end
end

RaidEvents.onRaidListSync = onRaidListSync
RaidEvents.onRaidHudSync = onRaidHudSync
RaidEvents.onRaidReportNotify = onRaidReportNotify
RaidEvents.onRaidAlarmNotify = onRaidAlarmNotify

return RaidEvents
