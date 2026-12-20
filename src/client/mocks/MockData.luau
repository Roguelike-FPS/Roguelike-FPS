--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))

local MockData = {}

-- Each call creates independent fixtures so tests can modify their own data.
function MockData.new(localPlayerId: Types.PlayerId?, opponentId: Types.PlayerId?)
	local playerId = localPlayerId or 1
	local otherId = opponentId or 2
	local player: Types.PlayerState = {
		playerId = playerId,
		team = "A",
		stats = { health = 100, maxHealth = 100, moveSpeed = 16, jumpPower = 50 },
		weaponId = "BasicGun",
		augments = {},
	}
	local weapon: Types.WeaponState = { weaponId = "BasicGun", ammo = 8, reloading = false }
	local projectile: Types.Projectile = {
		id = "mock-projectile-1",
		shooterId = playerId,
		origin = Vector3.new(0, 5, 0),
		direction = Vector3.new(0, 0, -1),
		stats = { speed = 280, radius = 0.4, count = 1, element = "None" },
	}
	local weaponDefinition: Types.Weapon = {
		id = weapon.weaponId,
		damage = 25,
		fireInterval = 0.3,
		magazineSize = weapon.ammo,
		reloadTime = 1.5,
		projectile = table.clone(projectile.stats),
	}
	local hit: Types.HitResult = {
		projectileId = projectile.id,
		position = Vector3.new(0, 5, -30),
		targetId = otherId,
		damage = 25,
	}
	local miss: Types.HitResult = {
		projectileId = projectile.id,
		position = Vector3.new(0, 5, -60),
		damage = 0,
	}
	local offer: Types.AugmentOffer = {
		id = "mock-offer-1",
		roundNumber = 1,
		choices = {
			{ id = "Shotgun", level = 1 },
			{ id = "Health", level = 1 },
			{ id = "MoveSpeed", level = 1 },
		},
	}
	local match: Types.MatchState = {
		id = "mock-match-1",
		mapId = "Arena01",
		players = { playerId, otherId },
		phase = "Fighting",
		round = { number = 1, score = { A = 0, B = 0 }, remainingTime = 60 },
	}
	local room: Types.Room = {
		id = "mock-room-1",
		hostId = playerId,
		players = { playerId, otherId },
		isPublic = true,
	}
	local inventory: Types.Inventory = {
		ownedItems = { "BasicGun" },
		equippedItems = { "BasicGun" },
		currency = 100,
	}
	return {
		player = player,
		weapon = weapon,
		weaponDefinition = weaponDefinition,
		projectile = projectile,
		hit = hit,
		miss = miss,
		offer = offer,
		match = match,
		room = room,
		inventory = inventory,
	}
end

return MockData
