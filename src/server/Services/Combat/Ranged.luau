--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types)
local Projectiles = require(ReplicatedStorage.Shared.configs.Projectiles)
local Ballistics = require(ReplicatedStorage.Shared.Ballistics)
local Net = require(ReplicatedStorage.Shared.Net)
local BaseService = require(ServerScriptService.Server.Services.BaseService)
local CreativeService = require(ServerScriptService.Server.Services.CreativeService)
local RaidService = require(ServerScriptService.Server.Services.RaidService)
local Validation = require(ServerScriptService.Server.Services.Combat.Validation)
local Dummies = require(ServerScriptService.Server.Services.Combat.Dummies)
local Wounds = require(ServerScriptService.Server.Services.Combat.Wounds)

type WeaponConfig = Types.WeaponConfig

local ATTACK_EFFECT_BROADCAST_RADIUS = 250
local PROJECTILE_BROADCAST_RADIUS = 400

local findTargetCharacter = Validation.FindTargetCharacter
local findBuildPieceUid = Validation.FindBuildPieceUid
local findRaidPieceUid = Validation.FindRaidPieceUid
local validateAttackOrigin = Validation.ValidateAttackOrigin

local activeProjectilesByPlayer: { [Player]: number } = {}
local nextProjectileSeq = 0

local Ranged = {}

local function broadcastAttackEffect(
	attacker: Player,
	weaponId: string,
	category: Types.WeaponCategory,
	origin: Vector3,
	endPos: Vector3,
	didHit: boolean,
	isHeadshot: boolean
)
	local effectEvent = Net.GetEvent(Net.Events.AttackEffect)
	if category == "Melee" then
		if didHit and attacker.Parent == Players then
			effectEvent:FireClient(attacker, attacker, weaponId, origin, endPos, didHit, isHeadshot)
		end
		return
	end

	for _, other in Players:GetPlayers() do
		if other == attacker then
			effectEvent:FireClient(other, attacker, weaponId, origin, endPos, didHit, isHeadshot)
			continue
		end
		local char = other.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if hrp and hrp:IsA("BasePart") then
			local pos = hrp.Position
			if
				(pos - origin).Magnitude <= ATTACK_EFFECT_BROADCAST_RADIUS
				or (pos - endPos).Magnitude <= ATTACK_EFFECT_BROADCAST_RADIUS
			then
				effectEvent:FireClient(other, attacker, weaponId, origin, endPos, didHit, isHeadshot)
			end
		end
	end
end
local function broadcastProjectileSpawn(
	projectileId: string,
	shooter: Player,
	projectileConfigId: string,
	origin: Vector3,
	velocity: Vector3,
	gravity: number,
	drag: number?
)
	local spawnEvent = Net.GetEvent(Net.Events.ProjectileSpawn)
	for _, other in Players:GetPlayers() do
		if other == shooter then
			spawnEvent:FireClient(other, projectileId, shooter, projectileConfigId, origin, velocity, gravity, drag)
			continue
		end
		local char = other.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if hrp and hrp:IsA("BasePart") and (hrp.Position - origin).Magnitude <= PROJECTILE_BROADCAST_RADIUS then
			spawnEvent:FireClient(other, projectileId, shooter, projectileConfigId, origin, velocity, gravity, drag)
		end
	end
end
local function launchServerProjectile(
	player: Player,
	character: Model,
	hrp: BasePart,
	weaponId: string,
	weapon: WeaponConfig,
	projectileConfigId: string,
	requestedOrigin: Vector3,
	unitDir: Vector3,
	chargeRatio: number
)
	local projCfg = Projectiles[projectileConfigId]
	if projCfg == nil then
		if activeProjectilesByPlayer[player] ~= nil then
			activeProjectilesByPlayer[player] = math.max(0, activeProjectilesByPlayer[player] - 1)
		end
		return
	end

	local clampedCharge = math.clamp(chargeRatio, 0, 1)
	local speed = projCfg.Speed
	if projCfg.MinSpeed ~= nil and projCfg.MaxSpeed ~= nil then
		speed = projCfg.MinSpeed + (projCfg.MaxSpeed - projCfg.MinSpeed) * clampedCharge
	end

	local minDmg = weapon.MinDamage or projCfg.MinDamage or weapon.Damage
	local maxDmg = weapon.Damage
	local baseDamage = minDmg + (maxDmg - minDmg) * clampedCharge
	local headMult = weapon.HeadshotMultiplier or projCfg.HeadshotMultiplier or 1.5
	local isDirect = projCfg.ImpactKind == "Direct"

	local safeOrigin = validateAttackOrigin(character, hrp, requestedOrigin)
	local initialVelocity = unitDir * speed
	local maxLifetime = math.min(projCfg.MaxLifetime, Types.MAX_PROJECTILE_LIFETIME)
	local hitTargets: { [Model]: boolean } = {}

	local excludeInstances: { Instance } = { character }
	if isDirect then
		local lootFolder = Validation.GetLootFolder()
		if lootFolder ~= nil then
			table.insert(excludeInstances, lootFolder)
		end
	end

	nextProjectileSeq += 1
	local projectileId = string.format("proj_%d_%d", player.UserId, nextProjectileSeq)

	local released = false
	local function releaseActiveSlot()
		if released then
			return
		end
		released = true
		if activeProjectilesByPlayer[player] ~= nil then
			activeProjectilesByPlayer[player] = math.max(0, activeProjectilesByPlayer[player] - 1)
		end
	end

	broadcastProjectileSpawn(projectileId, player, projectileConfigId, safeOrigin, initialVelocity, projCfg.Gravity)

	Ballistics.Spawn({
		Id = projectileId,
		Origin = safeOrigin,
		InitialVelocity = initialVelocity,
		Gravity = projCfg.Gravity,
		MaxLifetime = maxLifetime,
		ExcludeInstances = excludeInstances,
		OnHit = function(hitResult: RaycastResult)
			releaseActiveSlot()
			if isDirect then
				local didHit = false
				local isHeadshot = false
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
					local hitDistance = (hitResult.Position - safeOrigin).Magnitude
					local finalDamage, hitZone = Ballistics.ComputeFinalDamage(
						baseDamage,
						hitResult.Instance,
						hitDistance,
						weapon.Range,
						headMult,
						weapon.FalloffStartRatio,
						weapon.MinFalloffMultiplier
					)
					isHeadshot = hitZone == "Head"
					targetModel:SetAttribute("LastAttackerUserId", player.UserId)
					CreativeService.ApplyPlayerDamage(targetHumanoid, finalDamage)
					Dummies.ReportHit(targetModel, hitResult.Instance, finalDamage, hitDistance, player)
					local targetPlayer = Players:GetPlayerFromCharacter(targetModel)
					if targetPlayer ~= nil then
						RaidService.NotifyRaiderDamaged(targetPlayer)
						Wounds.Apply(targetPlayer, targetHumanoid, hitZone, weapon.BleedChance or 0)
					end
				else
					local structDmg = projCfg.StructureDamage or weapon.Damage
					local buildUid = findBuildPieceUid(hitResult.Instance)
					if buildUid ~= nil then
						local hitPiece = BaseService.DamagePiece(buildUid, structDmg, "Bullet", player)
						if hitPiece then
							didHit = true
						end
					else
						local raidUid = findRaidPieceUid(hitResult.Instance)
						if raidUid ~= nil then
							local hitRaidPiece = RaidService.DamageRaidPiece(raidUid, structDmg, "Bullet", player)
							if hitRaidPiece then
								didHit = true
							end
						end
					end
				end

				if didHit and player.Parent == Players then
					Net.GetEvent(Net.Events.AttackEffect)
						:FireClient(player, player, weaponId, safeOrigin, hitResult.Position, true, isHeadshot)
				end
				return
			end

			local blastOrigin = hitResult.Position + hitResult.Normal * 0.25
			if projCfg.ImpactKind == "Emp" then
				RaidService.TriggerEmpPulse(
					blastOrigin,
					projCfg.BlastRadius,
					projCfg.EffectDuration or 10,
					player,
					projectileId
				)
				return
			elseif projCfg.ImpactKind == "Smoke" then
				RaidService.TriggerSmokeCloud(blastOrigin, projCfg.EffectDuration or 15, player, projectileId)
				return
			end

			RaidService.TriggerExplosion({
				Origin = blastOrigin,
				Radius = projCfg.BlastRadius,
				StructureDamage = projCfg.StructureDamage,
				PlayerDamage = projCfg.PlayerDamage,
				Attacker = player,
				SourceId = projectileConfigId,
				ProjectileId = projectileId,
				MinFalloffMultiplier = projCfg.MinFalloffMultiplier,
			})
		end,
		OnExpire = function()
			releaseActiveSlot()
		end,
	})
end

Ranged.ActiveProjectilesByPlayer = activeProjectilesByPlayer
Ranged.BroadcastAttackEffect = broadcastAttackEffect
Ranged.BroadcastProjectileSpawn = broadcastProjectileSpawn
Ranged.LaunchServerProjectile = launchServerProjectile

return Ranged
