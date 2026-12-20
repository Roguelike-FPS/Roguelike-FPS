--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))
local MockNetwork = require(script.Parent.MockNetwork)
local MockAugments = require(script.Parent.MockAugments)
local AimController = require(script.Parent.Parent.controllers.AimController)

local MockCombat = {}

local RANGE = 300

function MockCombat.start(
	player: Player,
	mock: MockNetwork.Mock,
	initial: Types.WeaponState,
	definition: Types.Weapon,
	opponentId: number,
	resolveOpponent: (number) -> Humanoid?
)
	local weapon = table.clone(initial)
	local magazineSize = definition.magazineSize
	local fireInterval = definition.fireInterval
	local reloadTime = definition.reloadTime
	local lastFire = -math.huge
	local shotNumber = 0
	local originalFire = mock.network.combat.fire.send
	local originalReload = mock.network.combat.reload.send
	local running = true
	local roundGeneration = 0
	local opponent: Humanoid? = nil
	local disconnectMatch = mock.network.match.state.subscribe(function(state)
		if state.phase == "Fighting" then
			opponent = resolveOpponent(opponentId)
		end
	end)
	local disconnectPlayer = mock.network.player.subscribe(function(state)
		if state.playerId == player.UserId then
			fireInterval, reloadTime = MockAugments.weaponTiming(definition, state.augments)
			print(string.format("[MockCombat] Timing fire=%.3fs reload=%.3fs", fireInterval, reloadTime))
		end
	end)

	local function publishWeapon()
		mock.emit.weapon(table.clone(weapon))
	end

	local function reload()
		if weapon.reloading or weapon.ammo == magazineSize then
			return
		end
		weapon.reloading = true
		local generation = roundGeneration
		local started = os.clock()
		publishWeapon()
		print("[MockCombat] Reload started")
		task.delay(reloadTime, function()
			if not running or generation ~= roundGeneration then
				return
			end
			weapon.ammo = magazineSize
			weapon.reloading = false
			publishWeapon()
			print(string.format("[MockCombat] Reload completed %d elapsed=%.3fs", weapon.ammo, os.clock() - started))
		end)
	end

	mock.network.combat.fire.send = function(request)
		originalFire(request)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = humanoid and humanoid.RootPart
		local now = os.clock()
		if not running or not character or not humanoid or not root or humanoid.Health <= 0 then
			return
		end
		if weapon.reloading or weapon.ammo <= 0 or now - lastFire < fireInterval or request.aimDirection.Magnitude < 0.001 then
			return
		end

		local direction = request.aimDirection.Unit
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { character }
		local origin = AimController.muzzlePosition(root, direction)
		local obstruction = workspace:Raycast(root.Position, origin - root.Position, params)
		local hit = obstruction or workspace:Raycast(origin, direction * RANGE, params)
		local opponentModel = opponent and opponent.Parent
		local targetHit = hit ~= nil and opponentModel ~= nil and hit.Instance:IsDescendantOf(opponentModel)
		local destination = if hit then hit.Position else origin + direction * RANGE
		local distance = (destination - origin).Magnitude

		lastFire = now
		weapon.ammo -= 1
		publishWeapon()
		shotNumber += 1
		local projectile: Types.Projectile = {
			id = "mock-shot-" .. tostring(shotNumber),
			shooterId = player.UserId,
			origin = origin,
			direction = direction,
			stats = table.clone(definition.projectile),
		}
		mock.emit.projectile(projectile)
		print("[MockCombat] Fire", projectile.id, "ammo", weapon.ammo)
		local generation = roundGeneration
		task.delay(if obstruction then 0 else distance / projectile.stats.speed, function()
			if running and generation == roundGeneration then
				local result: Types.HitResult = {
					projectileId = projectile.id,
					position = destination,
					targetId = if targetHit then opponentId else nil,
					damage = if targetHit then definition.damage else 0,
				}
				mock.emit.impact(result)
				if targetHit then
					mock.emit.hit(result)
				end
				print("[MockCombat] Impact", projectile.id)
			end
		end)
		if weapon.ammo == 0 then
			reload()
		end
	end

	mock.network.combat.reload.send = function(payload)
		originalReload(payload)
		if running then
			reload()
		end
	end

	publishWeapon()
	return {
		reset = function()
			roundGeneration += 1
			lastFire = -math.huge
			weapon.ammo = magazineSize
			weapon.reloading = false
			publishWeapon()
		end,
		destroy = function()
			running = false
			disconnectPlayer()
			disconnectMatch()
			mock.network.combat.fire.send = originalFire
			mock.network.combat.reload.send = originalReload
		end,
	}
end

return MockCombat
