--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Types = require(ReplicatedStorage.Shared.Types)
local Weapons = require(ReplicatedStorage.Shared.configs.Weapons)
local Projectiles = require(ReplicatedStorage.Shared.configs.Projectiles)
local Ballistics = require(ReplicatedStorage.Shared.Ballistics)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseService = require(ServerScriptService.Server.Services.BaseService)
local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local DataService = require(ServerScriptService.Server.Services.DataService)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local RaidService = require(ServerScriptService.Server.Services.RaidService)
local SecurityService = require(ServerScriptService.Server.Services.SecurityService)
local Validation = require(ServerScriptService.Server.Services.Combat.Validation)
local Melee = require(ServerScriptService.Server.Services.Combat.Melee)
local Ranged = require(ServerScriptService.Server.Services.Combat.Ranged)
local Dummies = require(ServerScriptService.Server.Services.Combat.Dummies)
local Firearms = require(ServerScriptService.Server.Services.Combat.Firearms)
local Magazines = require(ServerScriptService.Server.Services.Combat.Magazines)
local Stamina = require(ServerScriptService.Server.Services.Survival.Stamina)
local MagazineMath = require(ReplicatedStorage.Shared.MagazineMath)

type WeaponConfig = Types.WeaponConfig
type BallisticShotRequest = Types.BallisticShotRequest
type AmmoConfig = Types.AmmoConfig

local DEFAULT_MELEE_CONE_HALF_ANGLE_DEG = 42
local FIRE_RATE_JITTER_TOLERANCE = 0.05

local getWeaponForPlayer = Validation.GetWeaponForPlayer
local findTargetCharacter = Validation.FindTargetCharacter
local findBuildPieceUid = Validation.FindBuildPieceUid
local findRaidPieceUid = Validation.FindRaidPieceUid
local resolveDamageMultiplier = Validation.ResolveDamageMultiplier
local performServerRaycast = Validation.PerformServerRaycast
local validateAttackOrigin = Validation.ValidateAttackOrigin
local performServerMeleeSweep = Melee.PerformServerMeleeSweep
local broadcastAttackEffect = Ranged.BroadcastAttackEffect
local launchServerProjectile = Ranged.LaunchServerProjectile
local bindDummiesFolder = Dummies.BindDummiesFolder
local activeProjectilesByPlayer = Ranged.ActiveProjectilesByPlayer

local nextAllowedAttackTime: { [Player]: number } = {}
local isInitialized = false

local CombatService = {}

-- devWeaponId: только из CombatService.DevFire (DevHook); OnServerEvent его не передаёт.
local function onAttackRequest(player: Player, requestAny: any, devWeaponId: string?)
	if not SecurityService.CheckRateLimit(player, Net.Events.AttackRequest) then
		return
	end
	if not Types.IsValidShotRequest(requestAny) then
		if
			type(requestAny) == "table"
			and (
				requestAny.Damage ~= nil
				or requestAny.Multiplier ~= nil
				or requestAny.HitboxMultiplier ~= nil
				or requestAny.HeadshotMultiplier ~= nil
			)
		then
			SecurityService.LogSuspicious(player, Net.Events.AttackRequest, "TamperedShotPayload")
		end
		return
	end

	local request = requestAny :: BallisticShotRequest
	local chargeRatio = if request.ChargeRatio ~= nil then request.ChargeRatio else 1.0
	local origin = request.Origin
	local direction = request.Direction

	if
		DataService.IsTransferLocked(player)
		or DataService.IsTeleporting(player)
		or SecurityService.IsTransactionLocked(player)
	then
		return
	end
	if DataService.GetData(player) == nil then
		return
	end

	local character, hrp = SecurityService.GetAliveCharacterRoot(player)
	if not character or not hrp then
		return
	end

	if (origin - hrp.Position).Magnitude > Types.MAX_ATTACK_ORIGIN_OFFSET then
		SecurityService.LogSuspicious(player, Net.Events.AttackRequest, "OriginTooFar")
		return
	end

	local canAttack = false
	local weaponId = "fists"
	local weapon = Weapons.FISTS
	local firearmAmmo: AmmoConfig? = nil

	SecurityService.RunLocked(player, "AttackAmmo", function()
		if DataService.GetData(player) == nil or DataService.IsTransferLocked(player) then
			return
		end
		weaponId, weapon = getWeaponForPlayer(player)
		if devWeaponId ~= nil and Weapons[devWeaponId] ~= nil then
			weaponId, weapon = devWeaponId, Weapons[devWeaponId]
		end

		if request.WeaponId ~= nil and request.WeaponId ~= weaponId then
			SecurityService.LogSuspicious(player, Net.Events.AttackRequest, "WeaponMismatch")
			return
		end

		local now = os.clock()
		local nextAllowed = nextAllowedAttackTime[player] or 0
		local cooldownRequired = if weapon.DrawMinTime ~= nil
			then math.max(weapon.DrawMinTime, weapon.Cooldown)
			else weapon.Cooldown
		if (now + FIRE_RATE_JITTER_TOLERANCE) < nextAllowed then
			if (nextAllowed - now) > cooldownRequired * 0.5 then
				SecurityService.LogSuspicious(player, Net.Events.AttackRequest, "RapidFire")
			end
			return
		end

		if weapon.ProjectileId ~= nil then
			if Projectiles[weapon.ProjectileId] == nil then
				return
			end
			if (activeProjectilesByPlayer[player] or 0) >= Types.MAX_ACTIVE_PROJECTILES_PER_PLAYER then
				return
			end
		end
		local ammoCfg = Firearms.GetAmmo(weapon)
		if ammoCfg ~= nil and not Firearms.CanFire(player, ammoCfg) then
			return
		end

		if MagazineMath.IsMagazineWeapon(weapon) then
			-- Огнестрел: не в спринте и не раньше SprintToFireDelay после него; патрон — из магазина, не из инвентаря.
			if Stamina.IsFireLockedBySprint(player, weapon.SprintToFireDelay or 0) then
				return
			end
			if not Magazines.ConsumeRound(player, weaponId, weapon, devWeaponId ~= nil) then
				return
			end
		elseif weapon.AmmoId ~= nil and not CreativeService.IsCreative(player) then
			if not InventoryService.RemoveItem(player, weapon.AmmoId, 1) then
				return
			end
		end

		if weapon.ProjectileId ~= nil then
			activeProjectilesByPlayer[player] = (activeProjectilesByPlayer[player] or 0) + 1
		end
		if ammoCfg ~= nil then
			Firearms.Reserve(player, ammoCfg)
			firearmAmmo = ammoCfg
		end

		nextAllowedAttackTime[player] = math.max(now, nextAllowed) + cooldownRequired
		canAttack = true
	end)

	if not canAttack then
		return
	end

	local safeOrigin = validateAttackOrigin(character, hrp, origin)
	local unitDir = direction.Unit
	if weapon.ProjectileId ~= nil then
		launchServerProjectile(
			player,
			character,
			hrp,
			weaponId,
			weapon,
			weapon.ProjectileId,
			safeOrigin,
			unitDir,
			chargeRatio
		)
		return
	end
	if firearmAmmo ~= nil then
		Firearms.Fire(player, character, weaponId, weapon, firearmAmmo, safeOrigin, unitDir)
		return
	end

	local hitResult: RaycastResult? = nil
	local blockedBySmoke = false
	local hitscanStopPos = safeOrigin + unitDir * weapon.Range
	if weapon.Category == "Melee" then
		local coneHalf = weapon.MeleeConeHalfAngleDeg or DEFAULT_MELEE_CONE_HALF_ANGLE_DEG
		hitResult = performServerMeleeSweep(safeOrigin, unitDir, weapon.Range, coneHalf, character)
		if hitResult ~= nil then
			hitscanStopPos = hitResult.Position
		end
	else
		hitResult, blockedBySmoke, hitscanStopPos =
			performServerRaycast(safeOrigin, unitDir, weapon.Range, character, true)
	end

	local didHit = false
	local isHeadshot = false
	local endPos = hitscanStopPos
	local hitTargets: { [Model]: boolean } = {}

	if not blockedBySmoke and hitResult ~= nil then
		endPos = hitResult.Position
		local hitDistance = (endPos - safeOrigin).Magnitude
		if hitDistance <= (weapon.Range + Types.PING_DISTANCE_TOLERANCE) then
			local targetModel, targetHumanoid = findTargetCharacter(hitResult.Instance)
			if
				targetModel ~= nil
				and targetHumanoid ~= nil
				and targetModel ~= character
				and targetHumanoid.Health > 0
				and not hitTargets[targetModel]
			then
				hitTargets[targetModel] = true
				didHit = true
				local finalDamage: number
				if weapon.Category == "Melee" then
					local multiplier, headshot = resolveDamageMultiplier(weapon, hitResult.Instance, nil)
					isHeadshot = headshot
					finalDamage = math.max(1, math.floor(weapon.Damage * multiplier + 0.5))
				else
					local hitZone: Types.HitZone
					finalDamage, hitZone = Ballistics.ComputeFinalDamage(
						weapon.Damage,
						hitResult.Instance,
						hitDistance,
						weapon.Range,
						weapon.HeadshotMultiplier,
						weapon.FalloffStartRatio,
						weapon.MinFalloffMultiplier
					)
					isHeadshot = hitZone == "Head"
				end
				targetModel:SetAttribute("LastAttackerUserId", player.UserId)
				CreativeService.ApplyPlayerDamage(targetHumanoid, finalDamage)
				Dummies.ReportHit(targetModel, hitResult.Instance, finalDamage, hitDistance, player)
				local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
				if targetPlayer ~= nil then
					RaidService.NotifyRaiderDamaged(targetPlayer)
				end
			else
				local buildUid = findBuildPieceUid(hitResult.Instance)
				if buildUid ~= nil then
					local damageKind: BaseService.DamageKind = if weapon.Category == "Melee" then "Tool" else "Bullet"
					local hitPiece = BaseService.DamagePiece(buildUid, weapon.Damage, damageKind, player)
					if hitPiece then
						didHit = true
					end
				else
					local raidUid = findRaidPieceUid(hitResult.Instance)
					if raidUid ~= nil then
						local damageKind: BaseService.DamageKind = if weapon.Category == "Melee"
							then "Tool"
							else "Bullet"
						local hitRaidPiece = RaidService.DamageRaidPiece(raidUid, weapon.Damage, damageKind, player)
						if hitRaidPiece then
							didHit = true
						end
					end
				end
			end
		end
	end

	broadcastAttackEffect(player, weaponId, weapon.Category, safeOrigin, endPos, didHit, isHeadshot)
end

function CombatService.GetEquippedWeapon(player: Player): (string, WeaponConfig)
	return getWeaponForPlayer(player)
end

-- Только для ServerStorage.DevHook (Studio/DevTools): тот же путь, что AttackRequest, но без выбора слота хотбара.
function CombatService.DevFire(player: Player, weaponId: string, origin: Vector3, direction: Vector3)
	local request: BallisticShotRequest = {
		WeaponId = weaponId,
		Origin = origin,
		Direction = direction,
		ChargeRatio = 1,
		ClientTimestamp = Workspace:GetServerTimeNow(),
	}
	onAttackRequest(player, request, weaponId)
end

function CombatService.Init()
	if isInitialized then
		return
	end
	isInitialized = true

	Net.InitServer()
	Magazines.Init()

	Net.GetEvent(Net.Events.AttackRequest).OnServerEvent:Connect(function(player: Player, requestAny: any)
		onAttackRequest(player, requestAny, nil)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		nextAllowedAttackTime[player] = nil
		activeProjectilesByPlayer[player] = nil
		Firearms.Forget(player)
		Magazines.Forget(player)
	end)

	local dummiesFolder = Workspace:FindFirstChild("TestDummies")
	if dummiesFolder then
		bindDummiesFolder(dummiesFolder)
	else
		Workspace.ChildAdded:Connect(function(child: Instance)
			if child.Name == "TestDummies" then
				bindDummiesFolder(child)
			end
		end)
	end
end

return CombatService
