--!strict
-- 기본 능력치와 기본총. 값은 경기 클라이언트 Mock(MockData)과 같다.
local Paths = require(script:FindFirstAncestor("Server").Common.Paths)
local Types = require(Paths.Shared:WaitForChild("Types"))

export type Loadout = { stats: Types.PlayerStats, weapon: Types.Weapon }

local PlayerLoadout = {}

function PlayerLoadout.base(): Loadout
	return {
		stats = { health = 100, maxHealth = 100, moveSpeed = 16, jumpPower = 50 },
		weapon = {
			id = "BasicGun",
			damage = 25,
			fireInterval = 0.3,
			magazineSize = 8,
			reloadTime = 1.5,
			projectile = { speed = 280, radius = 0.4, count = 1, element = "None" },
		},
	}
end

return PlayerLoadout
