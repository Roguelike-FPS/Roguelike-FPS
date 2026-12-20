--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))
local MockNetwork = require(script.Parent.MockNetwork)
local MockAugments = require(script.Parent.MockAugments)

local MockCombat = {}

local RANGE = 300

function MockCombat.start(player: Player, mock: MockNetwork.Mock, initial: Types.WeaponState, definition: Types.Weapon)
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
		local camera = workspace.CurrentCamera
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local now = os.clock()
		if not running or not camera or not character or not humanoid or humanoid.Health <= 0 then
			return
		end
		if weapon.reloading or weapon.ammo <= 0 or now - lastFire < fireInterval or request.aimDirection.Magnitude < 0.001 then
			return
		end

		local aim = request.aimDirection.Unit
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { character }
		local cameraFrame = camera.CFrame
		local aimHit = workspace:Raycast(cameraFrame.Position, aim * RANGE, params)
		local aimPoint = if aimHit then aimHit.Position else cameraFrame.Position + aim * RANGE
		local origin = cameraFrame.Position + cameraFrame.RightVector * 0.65 - cameraFrame.UpVector * 0.45 + aim * 1.5
		local offset = aimPoint - origin
		if offset.Magnitude < 0.001 then
			return
		end
		local direction = offset.Unit
		local hit = workspace:Raycast(origin, direction * RANGE, params)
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
		task.delay(distance / projectile.stats.speed, function()
			if running then
				mock.emit.impact({ projectileId = projectile.id, position = destination, damage = 0 })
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
			mock.network.combat.fire.send = originalFire
			mock.network.combat.reload.send = originalReload
		end,
	}
end

return MockCombat
