--!strict
local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interfaces = require(Shared:WaitForChild("Interfaces"))
local Types = require(Shared:WaitForChild("Types"))

local CombatEffects = {}
local MAX_EFFECT_LIFETIME = 15
local TRAIL_LIFETIME = 0.075
local FIRE_SOUND_ID = "rbxassetid://2811598570"
local RELOAD_SOUND_ID = "rbxassetid://2176893586"

local colors = {
	None = Color3.fromRGB(255, 203, 94),
	Ice = Color3.fromRGB(100, 221, 255),
	Fire = Color3.fromRGB(255, 89, 52),
	Poison = Color3.fromRGB(134, 235, 87),
}

type ActiveProjectile = {
	part: Part,
	trail: Trail,
	direction: Vector3,
	speed: number,
	age: number,
}

local function visualPart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	return part
end

local function makeSound(name: string, id: string, volume: number): Sound
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = id
	sound.Volume = volume
	sound.RollOffMinDistance = 12
	sound.RollOffMaxDistance = 180
	return sound
end

function CombatEffects.new(player: Player, combat: Interfaces.ClientCombat)
	local projectiles: { [string]: ActiveProjectile } = {}
	local soundInstances: { [Instance]: boolean } = {}
	local lastFireSound: { [number]: number } = {}
	local impactEffects: { [Part]: boolean } = {}
	local reloading = false
	local reloadSound: Sound? = nil
	local fireTemplate = makeSound("DuelFireSound", FIRE_SOUND_ID, 0.55)
	local reloadTemplate = makeSound("DuelReloadSound", RELOAD_SOUND_ID, 0.6)
	task.spawn(function()
		ContentProvider:PreloadAsync({ fireTemplate, reloadTemplate })
	end)

	local function playSound(template: Sound, origin: Vector3?)
		local sound = template:Clone()
		local cleanup: Instance = sound
		if origin then
			local emitter = visualPart("DuelSoundEmitter")
			emitter.Transparency = 1
			emitter.Size = Vector3.one
			emitter.Position = origin
			emitter.Parent = workspace
			sound.Parent = emitter
			cleanup = emitter
		else
			sound.Parent = SoundService
		end
		sound.Ended:Once(function()
			soundInstances[cleanup] = nil
			cleanup:Destroy()
		end)
		soundInstances[cleanup] = true
		cleanup.Destroying:Once(function()
			soundInstances[cleanup] = nil
		end)
		Debris:AddItem(cleanup, 6)
		sound:Play()
		return sound
	end

	local function removeProjectile(id: string, position: Vector3?)
		local active = projectiles[id]
		if not active then
			return
		end
		projectiles[id] = nil
		if position then
			active.part.CFrame = CFrame.lookAlong(position, active.direction)
		end
		active.part.Transparency = 1
		active.trail.Enabled = false
		Debris:AddItem(active.part, TRAIL_LIFETIME)
	end

	local function onProjectile(projectile: Types.Projectile)
		if projectiles[projectile.id] or projectile.direction.Magnitude < 0.001 or projectile.stats.speed <= 0 then
			return
		end
		local direction = projectile.direction.Unit
		local width = math.max(0.15, projectile.stats.radius * 2)
		local part = visualPart("DuelProjectile")
		part.Material = Enum.Material.Neon
		part.Color = colors[projectile.stats.element] or colors.None
		part.Size = Vector3.new(width, width, math.max(width, 1.2))
		part.CFrame = CFrame.lookAlong(projectile.origin, direction)

		local left = Instance.new("Attachment")
		left.Position = Vector3.new(-width / 2, 0, 0)
		left.Parent = part
		local right = Instance.new("Attachment")
		right.Position = Vector3.new(width / 2, 0, 0)
		right.Parent = part
		local trail = Instance.new("Trail")
		trail.Attachment0 = left
		trail.Attachment1 = right
		trail.FaceCamera = true
		trail.Lifetime = TRAIL_LIFETIME
		trail.Color = ColorSequence.new(part.Color)
		trail.Transparency = NumberSequence.new(0.1, 1)
		trail.Parent = part
		part.Parent = workspace
		projectiles[projectile.id] = {
			part = part,
			trail = trail,
			direction = direction,
			speed = projectile.stats.speed,
			age = 0,
		}

		local now = os.clock()
		if now - (lastFireSound[projectile.shooterId] or -math.huge) >= 0.04 then
			lastFireSound[projectile.shooterId] = now
			playSound(fireTemplate, if projectile.shooterId == player.UserId then nil else projectile.origin)
		end
	end

	local disconnectProjectile = combat.projectile.subscribe(onProjectile)
	local disconnectImpact = combat.impact.subscribe(function(result)
		local active = projectiles[result.projectileId]
		removeProjectile(result.projectileId, result.position)
		if not active then
			return
		end
		local targetHit = result.targetId ~= nil
		if not targetHit then
			local offset = active.direction * (active.part.Size.X / 2 + 0.2)
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = if player.Character then { player.Character } else {}
			-- The transport also uses Impact to end shots that reach maximum range.
			if not workspace:Raycast(result.position - offset, offset * 2, params) then
				return
			end
		end
		local flash = visualPart(if targetHit then "DuelTargetImpact" else "DuelWallImpact")
		flash.Shape = Enum.PartType.Ball
		flash.Material = Enum.Material.Neon
		flash.Color = if targetHit then Color3.fromRGB(255, 95, 77) else Color3.fromRGB(255, 205, 114)
		flash.Size = Vector3.one * (if targetHit then 0.65 else 0.4)
		flash.Position = result.position - active.direction * (flash.Size.X / 2)
		flash.Parent = workspace
		impactEffects[flash] = true
		flash.Destroying:Once(function()
			impactEffects[flash] = nil
		end)
		Debris:AddItem(flash, 0.16)
	end)
	local disconnectWeapon = combat.weapon.subscribe(function(state)
		if state.reloading and not reloading then
			reloadSound = playSound(reloadTemplate, nil)
		elseif not state.reloading and reloading and reloadSound then
			reloadSound:Destroy()
			reloadSound = nil
		end
		reloading = state.reloading
	end)

	local update = RunService.RenderStepped:Connect(function(dt)
		for id, active in projectiles do
			active.age += dt
			if active.age >= MAX_EFFECT_LIFETIME then
				removeProjectile(id)
			else
				active.part.CFrame += active.direction * active.speed * dt
			end
		end
	end)

	local function reset()
		for id in projectiles do
			removeProjectile(id)
		end
		for instance in table.clone(soundInstances) do
			instance:Destroy()
		end
		for flash in table.clone(impactEffects) do
			flash:Destroy()
		end
		table.clear(lastFireSound)
		reloadSound = nil
		reloading = false
	end

	return {
		reset = reset,
		destroy = function()
			update:Disconnect()
			disconnectProjectile()
			disconnectImpact()
			disconnectWeapon()
			reset()
			fireTemplate:Destroy()
			reloadTemplate:Destroy()
		end,
	}
end

return CombatEffects
